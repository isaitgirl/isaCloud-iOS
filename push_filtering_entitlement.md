> Nota (28/10/2026): este é o texto-modelo do Monal (escrito por quem mantém o Monal, em primeira pessoa), colado no pedido do isaCloud sem adaptação. Os números do pedido e do contato com a Apple ficam em `isaCloud/local/NOTAS-LOCAIS.md`. Se a Apple pedir uma explicação nova, escrever uma específica do isaCloud (TestFlight, não ad hoc).

# Explain why existing APIs are not adequate for your app.
I'm a co-developer of the App Monal (see https://github.com/monal-im/Monal.
I'm using this dev-account to do an adhoc distribution of alpha-versions before my changes hit the betatesters via the main repo.

The app is an xmpp instant messaging app, needing the ability to silence incoming pushes that hit the NotificationServiceExtension is essential, mainly because:
1. The federated xmpp servers often don't send the right amount of pushes which can result in more pushes than the server has messages to offer.
2. We want to provide the ability to dismiss notifications if a message was read on another device and mark the message as read inside the app (XEP-0333 fwiw)
3. some groupchat (MUC in xmpp speach) features are only possible if we can silence incoming pushes (e.g. only notify if my name is mentioned in the group)
4. muted threads are only possible when allowed to use this entitlement
5. Last message correction (XEP-0308) needs this, too
6. Supporting many more advanced XMPP features needs this, too, for example encrypted arbitrary payloads (XEP-0420) or incoming calls/filetransfers using jingle message initiation (XEP-035)

# Explain why your app doesn’t show a visible notification each time a push notification is received.
Just see the previous explanation, many XMPP features can not be implemented (without heavily disturbing the user) if we are forced to show a visible notification each time we get a push notification.

In the past Monal used VOIP pushes to do all of this, but since iOS 13 this sadly isn't possible anymore.

# When your extension runs, what system and network resources does it need?
It needs internet access to connect to the remote XMPP server and receive whatever data is waiting to be retrieved, most probably incoming messages, message read dismissals etc. (see above).
The memory footprint should be minimal. The main app and the extension share the same codebase (except the UI parts of course) and running the main app in the simulator consumes about 23MB of memory and only a few KB of traffic to login to the xmpp account and retrieve the pending data.
Retrieving the data does take about 3-5 seconds if only a few messages are pending and slightly longer, if more data is pending.

# How often does your extension run? What can trigger it to run?
The remote xmpp server the user uses can trigger an extension run if it deems it necessary (e.g. some messages are waiting). See XEP-357 and my push appserver implementation over here: https://github.com/tmolitor-stud-tu/mod_push_appserver/

The app uses CSI (XEP-0352) to tell the xmpp server if it is backgrounded, which will make sure the server will only send out pushes if it is absolutely necessary.
If the user is in many (active) groups or has very active chat partners the extension can be run every minute or maybe even slightly more often, if the user does not have such active chat contacts the extension might only be run every 2-12 hours or even less often. It mainly depends on the usage pattern of the user (and his contacts of course).

---

# Segundo pedido: extensão do `.dev` (16/12/2026)

> O primeiro pedido (texto acima) foi aprovado em 16/12/2026 só para o App ID de produção da extensão (`br.com.isacloud.messenger.notificationService`). O App ID da extensão do `.dev` não oferece a capability, então foi preciso um pedido novo, com texto próprio do isaCloud. O número do pedido de produção, citado no texto enviado, fica em `isaCloud/local/NOTAS-LOCAIS.md`.

**App Information**
- App Name: `isaCloud.dev`
- App Store URL: `Not on the App Store yet (TestFlight only)` (se for obrigatório)
- Apple ID of App: o do isaCloud de produção (App Store Connect → App Information), caso o `.dev` não tenha registro próprio
- Bundle ID of the Notification Service Extension: `br.com.isacloud.messenger.dev.notificationService`
- Use case: end-to-end encrypted messaging

## Explain why existing APIs are not adequate for your app.
isaCloud.dev is the development variant of isaCloud (bundle br.com.isacloud.messenger), an XMPP instant messenger based on the open source app Monal. The entitlement was already granted for the production Notification Service Extension (br.com.isacloud.messenger.notificationService, request <ID em NOTAS-LOCAIS>). The .dev variant has its own bundle ID so we can test changes on real devices, receiving real pushes through the APNs sandbox, side by side with the production app. Without the entitlement, the .dev build behaves differently from production exactly in the code we most need to test before shipping.

Messages are end-to-end encrypted with OMEMO, so neither our push server nor the user's XMPP server can read them or decide whether a message deserves a notification. Only the extension, after connecting and decrypting, knows whether there is something to show. Without the entitlement we cannot:
1. dismiss a notification when the message was already read on another device (XEP-0333);
2. notify only on mentions in group chats;
3. respect muted conversations;
4. handle message corrections (XEP-0308) and reactions without a new alert;
5. ignore pushes that bring no new message (federated XMPP servers may send more pushes than there are messages);
6. report incoming calls (XEP-0353) to CallKit from the extension.

## Explain why your app doesn't show a visible notification each time a push notification is received.
A push only means "there may be something new on the server". The extension connects, fetches and decrypts what is pending, and then shows one notification per real message. Pushes that bring only read markers, corrections, reactions, messages in muted conversations or group messages without a mention must not disturb the user. Without the entitlement every one of these pushes becomes a visible notification with no content, which is what the .dev build shows today.

## When your extension runs, what system and network resources does it need?
Network access to connect to the user's XMPP server (TLS), fetch the pending stanzas and disconnect. It reads and writes the app's shared database in the app group and the keychain (OMEMO keys). Usually it finishes in a few seconds, and the session state is saved so the next run resumes quickly. It does no background work beyond handling the push.

## How often does your extension run? What can trigger it to run?
Only an incoming push. The user's XMPP server sends it through XEP-0357 to our push server (fpush), which forwards it to APNs. Our server uses Client State Indication (XEP-0352) and server-side filtering: while the app is in the background, group chat traffic without a mention, presences and read markers are held back or dropped, so pushes are sent only for things that may need the user's attention. How often it runs depends on the user's conversations: from a few times a day up to about once a minute in very active chats. The .dev variant is installed only on the developers' test devices.
