//
//  ChannelMemberList.swift
//  Monal
//
//  Created by Friedrich Altheide on 17.02.24.
//  Copyright © 2024 monal-im.org. All rights reserved.
//

struct ChannelMemberList: View {
    private let account: xmpp
    @State private var ownAffiliation: String;
    @State private var ownRole: String;
    @StateObject var channel: ObservableKVOWrapper<MLContact>
    @State private var participants: OrderedDictionary<String, [String:String]>
    //isaCloud: changes when the hats of an occupant of this channel change, so the pills are read again
    @State private var hatsVersion = 0

    init(mucContact: ObservableKVOWrapper<MLContact>) {
        account = mucContact.obj.account! as xmpp
        _channel = StateObject(wrappedValue:mucContact)
        _ownAffiliation = State(wrappedValue:kMucAffiliationNone)
        _ownRole = State(wrappedValue:kMucRoleNone)
        _participants = State(wrappedValue:OrderedDictionary<String, [String:String]>())
    }
    
    func updateParticipantList() {
        ownAffiliation = DataLayer.sharedInstance().getOwnAffiliation(inGroupOrChannel:channel.obj) ?? kMucAffiliationNone
        ownRole = DataLayer.sharedInstance().getOwnRole(inGroupOrChannel:channel.obj) ?? kMucRoleNone
        participants.removeAll(keepingCapacity:true)
        for memberInfo in Array(DataLayer.sharedInstance().getMembersAndParticipants(ofMuc:channel.contactJid, forAccountID:account.accountID)) {
            //ignore ourselves
            if let jid = memberInfo["participant_jid"] as? String ?? memberInfo["member_jid"] as? String {
                if jid == account.connectionProperties.identity.jid {
                    continue
                }
            }
            if let nick = memberInfo["room_nick"] as? String {
                participants[nick] = [
                    "affiliation": memberInfo["affiliation"] as? String ?? kMucAffiliationNone,
                    "role": memberInfo["role"] as? String ?? kMucRoleNone,
                ]
            }
        }
        //isaCloud: by level (owner, admin, moderator, member, visitor), then by name
        participants.sort { a, b in
            let levelA: Int = mucMemberLevel(a.value["affiliation"], a.value["role"])
            let levelB: Int = mucMemberLevel(b.value["affiliation"], b.value["role"])
            if levelA != levelB {
                return levelA < levelB
            }
            if isaCloudNameIsBefore(a.key, b.key) {
                return true
            }
            if isaCloudNameIsBefore(b.key, a.key) {
                return false
            }
            return a.key < b.key
        }
    }
    

    var body: some View {
        List {
            Section(header: Text("\(self.channel.contactDisplayName as String) (affiliation: \(mucAffiliationToString(ownAffiliation, ownRole)))")) {
                ForEach(participants.keys, id: \.self) { participant_key in
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .center) {
                                Text(participant_key)
                                Spacer()
                                Text(mucAffiliationToString(participants[participant_key]?["affiliation"], participants[participant_key]?["role"]))
                            }
                            //isaCloud: the hats of the participant, as pills below its nick
                            MucHatPills(hats: MucHatStore.hats(room: channel.contactJid, nick: participant_key, accountID: account.accountID))
                        }
                    }
                    .id(hatsVersion)
                }
            }
        }
        .navigationBarTitle(Text("Channel Participants"), displayMode: .inline)
        .onAppear {
            updateParticipantList()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucHatsUpdated)).receive(on: RunLoop.main)) { notification in
            if (notification.userInfo?["room"] as? String) == channel.contactJid {
                hatsVersion += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucParticipantsAndMembersUpdated)).receive(on: RunLoop.main)) { notification in
            if let xmppAccount = notification.object as? xmpp, let contact = notification.userInfo?["contact"] as? MLContact {
                DDLogVerbose("Got muc participants/members update from account \(xmppAccount)...")
                if contact == channel {
                    updateParticipantList()
                }
            }
        }
    }
}

struct ChannelMemberList_Previews: PreviewProvider {
    static var previews: some View {
        ChannelMemberList(mucContact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(3)));
    }
}
