//
//  ContactEntry.swift
//  Monal
//
//  Created by Friedrich Altheide on 28.11.23.
//  Copyright © 2023 monal-im.org. All rights reserved.
//

struct ContactEntry<AdditionalContent: View>: View {
    let selfnotesPrefix: Bool
    let fallback: String?
    @ViewBuilder let additionalContent: () -> AdditionalContent
    @ScaledMetric(relativeTo:.body) private var size40px: CGFloat = 40
    
    @StateObject var contact: ObservableKVOWrapper<MLContact>
    //isaCloud: the jid of the account this contact belongs to, shown under the contact's own jid (nil: not shown)
    private var accountJid: String? = nil
    //isaCloud: a label on the right of the row (participation state of groups and channels, "Archived"), only shown in the contacts lists (see showingArchivedLabel)
    private var showsArchivedLabel = false
    //isaCloud circles: a line under the texts of the contact (the circle tags in the contacts list), aligned with the name and not with the avatar (nil: not shown)
    private var footer: AnyView? = nil
    
    init(contact:MLContact, selfnotesPrefix: Bool = true, fallback: String? = nil) where AdditionalContent == EmptyView {
        self.init(contact:contact, selfnotesPrefix:selfnotesPrefix, fallback:fallback, additionalContent:{ EmptyView() })
    }
    
    init(contact:MLContact, fallback: String?) where AdditionalContent == EmptyView {
        self.init(contact:contact, selfnotesPrefix:true, fallback:fallback, additionalContent:{ EmptyView() })
    }
    
    init(contact:MLContact, @ViewBuilder additionalContent: @escaping () -> AdditionalContent) {
        self.init(contact:contact, selfnotesPrefix:true, additionalContent:additionalContent)
    }
    
    init(contact:MLContact, fallback: String?, @ViewBuilder additionalContent: @escaping () -> AdditionalContent) {
        self.init(contact:contact, selfnotesPrefix:true, fallback:fallback, additionalContent:additionalContent)
    }
    
    init(contact:MLContact, selfnotesPrefix: Bool, @ViewBuilder additionalContent: @escaping () -> AdditionalContent) {
        self.init(contact:contact, selfnotesPrefix:selfnotesPrefix, fallback:nil, additionalContent:additionalContent)
    }
    
    init(contact:MLContact, selfnotesPrefix: Bool, fallback: String?, @ViewBuilder additionalContent: @escaping () -> AdditionalContent) {
        //create our own observable object to not trigger rendering for changes, not observed by us, but by an outer view
        _contact = StateObject(wrappedValue: ObservableKVOWrapper<MLContact>(contact))
        self.selfnotesPrefix = selfnotesPrefix
        self.fallback = fallback
        self.additionalContent = additionalContent
    }
    
    var body:some View {
        ZStack(alignment: .topLeading) {
            //isaCloud: an explicit gap between the avatar and the texts (the default one was close to zero in the members list)
            HStack(alignment: .center, spacing: 12) {
                Image(uiImage: contact.avatar)
                    .resizable()
                    .frame(width: size40px, height: size40px, alignment: .center)
                VStack(alignment: .leading) {
                    if selfnotesPrefix {
                        // use the if to make sure this view gets updated if the contact display name changes
                        // (the condition is never false, because contactDisplayName can not be nil)
                        if (contact.contactDisplayName as String?) != nil {
                            Text(contact.obj.contactDisplayName(withFallback:fallback))
                        }
                    } else {
                        // use the if to make sure this view gets updated if the contact display name changes
                        // (the condition is never false, because contactDisplayNameWithoutSelfnotesPrefix can not be nil)
                        if (contact.contactDisplayNameWithoutSelfnotesPrefix as String?) != nil {
                            Text(contact.obj.contactDisplayName(withFallback:fallback, andSelfnotesPrefix:false))
                        }
                    }
                    //isaCloud: the account sits between the name and the address, as in the list of conversations
                    if let accountJid = accountJid {
                        HStack(spacing: 3) {
                            Image(systemName: "person.crop.circle")
                            Text(accountJid)
                        }
                        .foregroundColor(Color(UIColor.secondaryLabel))
                        .font(.caption)
                    }
                    additionalContent()
                    //isaCloud: the address of a private group is a random string, meaningless to people: it is only shown in the group's details
                    if !(contact.isMuc && contact.mucType == kMucTypeGroup) {
                        //isaCloud: in the contacts lists the address stays on one line, cut in the middle, next to the state labels
                        Text(contact.contactJid as String)
                            .foregroundColor(Color(UIColor.secondaryLabel))
                            .font(.footnote)
                            .lineLimit(showsArchivedLabel ? 1 : nil)
                            .truncationMode(.middle)
                    }
                    if let footer = footer {
                        footer.padding(.top, 2)
                    }
                }
                //isaCloud: the state labels sit on the right of the row, in the contacts lists only
                if showsArchivedLabel && hasListLabel {
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        if isMucEntry && mucTypeOfEntry == kMucTypeChannel {
                            if isParticipating {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark")
                                    Text("Participant")
                                }
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .foregroundColor(.accentColor)
                            } else {
                                HStack(spacing: 3) {
                                    Image(systemName: "person.badge.plus")
                                    Text("Join")
                                }
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .foregroundColor(Color(UIColor.secondaryLabel))
                            }
                        }
                        if isMucEntry && mucTypeOfEntry == kMucTypeGroup && !isParticipating {
                            HStack(spacing: 3) {
                                Image(systemName: "xmark.circle.fill")
                                Text("Not participating")
                            }
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .foregroundColor(Color(UIColor.secondaryLabel))
                        }
                        if isWaitingForAcceptance {
                            //isaCloud: we asked this contact to add us and they have not accepted yet (grey, like the other state labels)
                            HStack(spacing: 3) {
                                Image(systemName: "clock")
                                Text("Waiting for acceptance")
                            }
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .foregroundColor(Color(UIColor.secondaryLabel))
                        }
                        if isArchivedEntry {
                            //isaCloud: icon (box with an arrow down) makes the label stand out; grey like the other state labels
                            //(baseline alignment: this symbol's arrow sticks out above the tray, so centering pushed the tray down and the text looked too high)
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                Text("Archived")
                            }
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .foregroundColor(Color(UIColor.secondaryLabel))
                        }
                    }
                }
            }
        }
    }
    
    //isaCloud: with more than one account enabled, the contacts list tells which account each contact belongs to
    func showingAccount(of contact: MLContact) -> Self {
        var copy = self
        copy.accountJid = HelperTools.accountJidToShow(forAccountID: contact.accountID)
        return copy
    }
    
    //isaCloud: the contacts lists show the participation state of groups and channels, and mark archived groups, channels and contacts with "Archived"
    func showingArchivedLabel() -> Self {
        var copy = self
        copy.showsArchivedLabel = true
        return copy
    }
    
    //isaCloud circles: a line under the texts of the contact, in the same column as the name (see footer)
    func showingFooter(_ footer: AnyView?) -> Self {
        var copy = self
        copy.footer = footer
        return copy
    }
    
    //isaCloud: the wrapper's dynamic members are read with an explicit type (see ObservableKVOWrapper)
    private var isArchivedEntry: Bool {
        let archived: Bool = contact.isArchived
        return archived
    }

    private var isMucEntry: Bool {
        let muc: Bool = contact.isMuc
        return muc
    }

    //isaCloud: true when we participate in the group or channel (it is in our favorites)
    private var isParticipating: Bool {
        let participating: Bool = contact.isInRoster
        return participating
    }

    private var mucTypeOfEntry: String? {
        contact.obj.mucType
    }

    //isaCloud: a 1:1 contact we asked to subscribe (not yet accepted, and we are not subscribed to them); not for groups, channels or ourselves
    private var isWaitingForAcceptance: Bool {
        let waiting: Bool = contact.hasOutgoingContactRequest
        let subscribedTo: Bool = contact.isSubscribedTo
        return waiting && !subscribedTo
    }

    //isaCloud: whether the row has any state label (channels always do: participant or join)
    private var hasListLabel: Bool {
        (isMucEntry && mucTypeOfEntry == kMucTypeChannel) || (isMucEntry && mucTypeOfEntry == kMucTypeGroup && !isParticipating) || isWaitingForAcceptance || isArchivedEntry
    }
}

#Preview {
    ContactEntry(contact:MLContact.makeDummyContact(0))
}

#Preview {
    ContactEntry(contact:MLContact.makeDummyContact(1))
}

#Preview {
    ContactEntry(contact:MLContact.makeDummyContact(2))
}

#Preview {
    ContactEntry(contact:MLContact.makeDummyContact(3))
}
