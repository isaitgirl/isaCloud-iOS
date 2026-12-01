//
//  ContactList.swift
//  Monal
//
//  Created by Jan on 15.12.22.
//  Copyright © 2022 monal-im.org. All rights reserved.
//

struct ContactPickerEntry: View {
    let contact : ObservableKVOWrapper<MLContact>
    let isPicked: Bool
    let isExistingMember: Bool

    var body:some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .center) {
                if(isExistingMember) {
                    Image(systemName: "checkmark.circle")
                        .foregroundColor(.gray)
                } else if(isPicked) {
                    Image(systemName: "checkmark.circle")
                        .foregroundColor(.accentColor)
                } else {
                    Image(systemName: "circle")
                }
                //isaCloud: with more than one account enabled, the account of the contact is shown too
                ContactEntry(contact: contact.obj).showingAccount(of: contact.obj)
            }
        }
    }
}

struct ContactPicker: View {
    typealias completionType = (OrderedSet<ObservableKVOWrapper<MLContact>>)->Void
    let account: xmpp
    @Binding var returnedContacts: OrderedSet<ObservableKVOWrapper<MLContact>>
    @State var selectedContacts: OrderedSet<ObservableKVOWrapper<MLContact>>
    @State var searchText = ""
    @State var freeJidText = ""
    @State var isEditingSearchInput = false
    //isaCloud: the completion is called only once, by one of the confirm actions; going back without them cancels
    @State private var confirmed = false
    @Environment(\.dismiss) private var dismiss
    let allowRemoval: Bool
    //isaCloud: lets the person add a JID that is not in the contacts (only for ordinary private groups)
    let allowsFreeJid: Bool
    //isaCloud: the members that were already there when the picker opened, to count only the new picks
    private let initialContacts: OrderedSet<ObservableKVOWrapper<MLContact>>
    let completion: completionType?

    init(_ account: xmpp, initializeFrom contacts: OrderedSet<ObservableKVOWrapper<MLContact>>, allowRemoval: Bool = true, allowsFreeJid: Bool = false, completion:completionType?) {
        self.account = account
        self.allowRemoval = allowRemoval
        self.allowsFreeJid = allowsFreeJid
        self.initialContacts = contacts
        self.completion = completion
        _selectedContacts = State(wrappedValue:OrderedSet())
        //use a temporary storage because we don't have a binding to the outside world but use the completion handler
        var storage = contacts
        _returnedContacts = Binding(
            get: { storage },
            set: { storage = $0 }
        )
        buildPreselectedContacts(contacts)
        DDLogError("self.allowRemoval = \(String(describing:self.allowRemoval))")
    }

    init(_ account: xmpp, binding returnedContacts: Binding<OrderedSet<ObservableKVOWrapper<MLContact>>>, allowRemoval: Bool = true) {
        self.account = account
        self.allowRemoval = allowRemoval
        self.allowsFreeJid = false
        self.initialContacts = returnedContacts.wrappedValue
        self.completion = nil
        _selectedContacts = State(wrappedValue:OrderedSet())
        _returnedContacts = returnedContacts
        buildPreselectedContacts(returnedContacts.wrappedValue)
    }

    private mutating func buildPreselectedContacts(_ source: OrderedSet<ObservableKVOWrapper<MLContact>>) {
        //build currently selected list of contacts
        var contactsTmp: OrderedSet<ObservableKVOWrapper<MLContact>> = OrderedSet()
        for contact in source {
            contactsTmp.append(contact)
        }
        _selectedContacts = State(wrappedValue:contactsTmp)
    }

    private var allContacts: OrderedSet<ObservableKVOWrapper<MLContact>> {
        //build list of all possible contacts on this account (excluding selfchat and other mucs)
        var contactsTmp: OrderedSet<ObservableKVOWrapper<MLContact>> = OrderedSet()
        for contact in DataLayer.sharedInstance().possibleGroupMembers(forAccount: account.accountID) {
            contactsTmp.append(ObservableKVOWrapper(contact))
        }
        return contactsTmp
    }

    private var searchResults : OrderedSet<ObservableKVOWrapper<MLContact>> {
        if searchText.isEmpty {
            return self.allContacts
        } else {
            var filteredContacts: OrderedSet<ObservableKVOWrapper<MLContact>> = OrderedSet()
            for contact in self.allContacts {
                if (contact.contactDisplayName as String).lowercased().contains(searchText.lowercased()) ||
                    (contact.contactJid as String).contains(searchText.lowercased()) {
                    filteredContacts.append(contact)
                }
            }
            return filteredContacts
        }
    }

    //isaCloud: a JID typed by the person that is no contact yet, as a contact object (not added to the roster)
    private func freeContact(for text: String) -> ObservableKVOWrapper<MLContact>? {
        let candidate: String = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard candidate.range(of: #"^[^\s@/]+@[^\s@/]+$"#, options: .regularExpression) != nil else { return nil }
        if allContacts.contains(where: { ($0.contactJid as String).lowercased() == candidate }) {
            return nil
        }
        if selectedContacts.contains(where: { ($0.contactJid as String).lowercased() == candidate }) {
            return nil
        }
        return ObservableKVOWrapper(MLContact.createContact(fromJid: candidate, andAccountID: account.accountID))
    }

    //isaCloud: the contacts picked now, not the ones that were already members when the picker opened
    private var newlySelectedContacts: OrderedSet<ObservableKVOWrapper<MLContact>> {
        selectedContacts.filter { contact in !initialContacts.contains(contact) }
    }

    //isaCloud: the number on the confirm button; in the binding mode (no completion) the selection is the whole list
    private var confirmCount: Int {
        return completion == nil ? selectedContacts.count : newlySelectedContacts.count
    }

    //isaCloud: the address card adds one contact and closes at once, so it is only usable with nothing else picked
    private func addByAddress() {
        guard !confirmed, let addressContact = freeContact(for: freeJidText) else { return }
        freeJidText = ""
        confirmed = true
        if let completion = completion {
            var single: OrderedSet<ObservableKVOWrapper<MLContact>> = OrderedSet()
            single.append(addressContact)
            completion(single)
        }
        dismiss()
    }

    //isaCloud: the confirm button of the footer; hands the selection back once and closes the screen
    private func confirmSelection() {
        guard !confirmed else { return }
        confirmed = true
        if let completion = completion {
            returnedContacts.removeAll()
            for contact in selectedContacts {
                returnedContacts.append(contact)
            }
            completion(returnedContacts)
        }
        dismiss()
    }

    //isaCloud: the address card: a text field and an add button, greyed out while contacts are picked below
    private var addressCard: some View {
        let jidIsValid: Bool = freeContact(for: freeJidText) != nil
        let blocked: Bool = !newlySelectedContacts.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.badge.plus")
                    .foregroundStyle(Color("isaCloudPink"))
                Text("Add by address")
                    .font(.headline)
            }
            HStack(spacing: 8) {
                TextField("name@server", text: $freeJidText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                    .padding(10)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
                Button {
                    addByAddress()
                } label: {
                    Text("Add")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(jidIsValid ? Color.white : Color.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(jidIsValid ? Color("isaCloudPink") : Color(.systemGray5), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!jidIsValid)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .disabled(blocked)
        .opacity(blocked ? 0.45 : 1)
    }

    //isaCloud: the confirm button in the navigation bar: an icon and the count, next to the title; counts the picked contacts and closes the screen
    private var confirmButton: some View {
        let enabled: Bool = confirmCount > 0
        return Button {
            confirmSelection()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle.badge.plus")
                Text("\(confirmCount)")
                    .monospacedDigit()
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(enabled ? Color("isaCloudPink") : Color.gray)
        }
        .disabled(!enabled)
        .accessibilityLabel(Text("Add (\(confirmCount))"))
    }

    var body: some View {
        if(allContacts.isEmpty && !allowsFreeJid) {
            Text("No contacts to show :(")
                .navigationTitle(Text("Contact Lists"))
        } else {
            List {
                //isaCloud: the address card is always on top, so the person finds how to add a JID that is no contact
                if allowsFreeJid {
                    Section {
                        addressCard
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }
                ForEach(searchResults) { contact in
                    let contactIsSelected = self.selectedContacts.contains(contact);
                    let contactIsAlreadyMember = self.returnedContacts.contains(contact);
                    ContactPickerEntry(contact: contact, isPicked: contactIsSelected, isExistingMember: !(!contactIsAlreadyMember || allowRemoval))
                        .onTapGesture {
                            // only allow changes to members that are not already part of the group
                            if(!contactIsAlreadyMember || allowRemoval) {
                                if(contactIsSelected) {
                                    self.selectedContacts.remove(contact)
                                } else {
                                    self.selectedContacts.append(contact)
                                }
                            }
                        }
                }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: nil)
            .listStyle(.inset)
            .navigationBarTitle(Text("Contact Selection"), displayMode: .inline)
            .toolbar {
                //isaCloud: the confirm button sits in the navigation bar, next to the title
                ToolbarItem(placement: .topBarTrailing) {
                    confirmButton
                }
            }
            .onChange(of: newlySelectedContacts.isEmpty) { _, nothingNew in
                //isaCloud: picking a contact from the list clears the address field, so only one way to add is used at a time
                if !nothingNew {
                    freeJidText = ""
                }
            }
            .onDisappear {
                //isaCloud: going back without the confirm button is a cancel, so the completion is not called here
                returnedContacts.removeAll()
                for contact in selectedContacts {
                    returnedContacts.append(contact)
                }
            }
        }
    }
}
