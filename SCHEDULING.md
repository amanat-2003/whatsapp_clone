# Scheduled messages

This adds **scheduled messages** to the WhatsApp clone. Type a message, **press and hold Send**, pick a day and time, and the app sends it then. Messages can repeat daily, weekly on chosen days (Mon–Sun), or monthly. It works in private chats and groups.

**It's free:** the app itself sends the messages, so you don't need Firebase's paid Blaze plan or a server.

The rest of the app is unchanged. It's built on [amanat-2003/whatsapp_clone](https://github.com/amanat-2003/whatsapp_clone), whose README states the MIT License. Keep that credit if you publish.

---

## How to use it

| Action | How |
|---|---|
| **Schedule a message** | Type a message, then **press and hold the green Send button**. Pick the day, time and repeat, then tap **Schedule**. |
| **Repeat on certain days** | In *Repeat*, choose **Every week on…** and tick the days (e.g. Mon, Wed, Fri). |
| **See, change or cancel** | Tap the **clock icon** at the top of the chat (the number shows how many are waiting). Use **⋮** to *Change time*, *Cancel* or *Delete*. |
| **When it's delivered** | It appears in the chat exactly like a normal message, for both people (or the whole group). The chat list updates too. |

A normal tap on Send still sends right away, as before.

### When does it actually go out?

The message is sent **from the sender's phone**, so:

| Sender's app at the scheduled time | What happens |
|---|---|
| Open (on screen) | Sent within about 20 seconds of the time. |
| In the background for a short while | Usually sent on time. Android may pause apps that stay in the background for long. |
| Closed, phone off, or no internet | Sent **as soon as the sender opens the app again** (and is online). |

Repeating messages that were missed while the app was closed are **not** sent several times in a row: the app sends one, then moves on to the next future time.

To send on time **even when the phone is off**, use the optional server sender below (needs the Blaze plan).

---

## Setup (Windows)

You need the app already working with your own Firebase project. Follow the original `README.md` first: `flutterfire configure`, enable Phone sign-in, create the Firestore database.

### 1. Add the security rules
1. Open `firestore.scheduled.rules` and copy the `match /scheduledMessages/{id} { … }` block.
2. In Firebase console → **Firestore Database → Rules**, paste it inside `match /databases/{database}/documents { … }`, next to your other rules, and click **Publish**.

> While your rules are still in **test mode** (`allow read, write: if request.time < …`), everything is allowed, so scheduling works even before this step, but there's no protection. Test mode also **expires after 30 days**, and then the whole app stops working. Write proper rules for the whole app before you publish it.

### 2. Run the app
```powershell
flutter pub get
flutter run
```
This adds one package, `flutter_timezone`, which detects your phone's time zone.

### 3. Test it
1. Sign in on two devices (e.g. your phone and an emulator) with two accounts.
2. On the first one, open a chat, type *Hello from the future*, **hold Send**, and choose a time 2 minutes ahead.
3. **Keep the app open** on that device. Within about 20 seconds of the chosen time, the message appears on both devices.
4. Try it again but close the app before the time. Nothing is sent until you open the app again, then it goes out straight away.

---

## How it works

```
App (hold Send) ──writes──▶ Firestore: scheduledMessages/{id}  (status: pending)
                                   │
The sender's app, every 20 seconds while open, and whenever it is opened
  1. finds its own pending messages whose time has come
  2. in ONE Firestore transaction:
       - checks the message is still pending
       - writes the chat message exactly as the app does
           private chat: users/{me}/chats/{them}/messages + users/{them}/chats/{me}/messages
                         + both chat-list entries
           group:        groups/{id}/chats/{msg} + the group's last-message fields
       - marks it sent, or moves it to the next repeat time
```

- **Exactly once:** the chat message and the status change are saved together in one transaction, so a message is never duplicated or lost, even if the same account is open on two phones.
- **No internet:** the message stays *Waiting* and is retried every 20 seconds until it goes through.
- **Permanent problems** (you left the group, or the contact deleted their account) mark it **Failed** with the reason, shown in the clock list.
- **Repeats** keep the same clock time on the sender's phone, including across daylight-saving changes. A monthly message on the 31st goes on the last day of shorter months.

### Files added or changed

| File | What it is |
|---|---|
| `lib/features/scheduled/models/scheduled_chat_message.dart` | Scheduled message, repeat options, first-send calculation |
| `lib/features/scheduled/models/delivery.dart` | Builds the chat-message writes; works out the next repeat time |
| `lib/features/scheduled/services/scheduled_sender.dart` | Sends due messages from the phone (every 20 s while open) |
| `lib/features/scheduled/repository/scheduled_repository.dart` | Save / change / cancel / delete scheduled messages; time zone |
| `lib/features/scheduled/widgets/schedule_sheet.dart` | The *Schedule message* sheet (day, time, repeat, weekdays) |
| `lib/features/scheduled/widgets/scheduled_list_sheet.dart` | Clock button + list of a chat's scheduled messages |
| `lib/screens/mobile_layout_screen.dart` | *Changed:* starts the sender when you're signed in |
| `lib/features/chat/widgets/bottom_text_field.dart` | *Changed:* hold Send to schedule (private chats) |
| `lib/features/groups/widgets/group_bottom_text_field.dart` | *Changed:* hold Send to schedule (groups) |
| `lib/features/chat/screens/mobile_chat_screen.dart`, `lib/features/groups/screens/group_chat_screen.dart` | *Changed:* clock button in the header |
| `pubspec.yaml` | *Changed:* adds `flutter_timezone` |
| `firestore.scheduled.rules` | Security rules to paste into your project |
| `functions/`, `firestore.indexes.json`, `firebase.json` | Optional server sender (see below) |

---

## Optional: send even when the phone is off (Blaze plan)

The `functions/` folder has a Cloud Function that checks every minute and sends due messages from Google's servers, so they go out on time even when the sender's phone is off. Firebase only runs timed functions on the **Blaze (pay as you go)** plan. A small app normally stays inside the free allowance, but a card is required.

You can switch it on at any time. The phone sender keeps working alongside it, and the two never send the same message twice: whichever one gets there first sends it.

1. Firebase console → ⚙ → **Usage and billing → Modify plan → Blaze**. Set a **budget alert** (e.g. $5).
2. Install **Node.js LTS** from nodejs.org, then in PowerShell:
   ```powershell
   npm install -g firebase-tools
   firebase login
   firebase use --add
   ```
   Pick your project and give it the alias `default`.
3. Deploy:
   ```powershell
   cd functions
   npm install
   cd ..
   firebase deploy --only functions,firestore:indexes
   ```
   If it asks whether to delete existing indexes, answer **No**. Index building takes a few minutes (Firestore → **Indexes**).
4. Check **Functions → Logs**: you'll see `Delivering 1 scheduled message(s)` when it sends one.

---

## Build the app on GitHub (no PC needed)

If your PC is short on disk space or memory, GitHub can build the app for you (free for public repos).

1. **Add your Firebase settings as a secret.** `lib/firebase_options.dart` isn't in the repo on purpose. Open it (`notepad lib\firebase_options.dart`), copy everything, then on GitHub go to your repo → **Settings → Secrets and variables → Actions → New repository secret**. Name: `FIREBASE_OPTIONS`, paste the file, then **Add secret**.
2. **Add the app's fingerprint to Firebase** (needed for phone sign-in). Firebase console → ⚙ **Project settings** → **Your apps** → the Android app → **Add fingerprint**, and add both:
   - SHA-1: `19:71:31:B9:7E:92:A7:C8:DF:ED:A1:A6:1D:DD:2A:DB:12:28:4E:8B`
   - SHA-256: `71:B0:C6:66:78:00:11:5D:AE:DB:97:0C:36:0F:E9:D6:B5:46:A8:2C:F6:E4:21:64:43:58:DD:B1:05:D9:20:93`

   These come from `android/app/debug.keystore`, the shared **debug** key every build uses (on GitHub and on your PC). Never use it for a store release.
3. **Build:** every push to `main` builds automatically, or go to **Actions → Build Android APK → Run workflow**. It takes about 10–15 minutes.
4. **Install:** open the finished run, download **whatsapp-clone-apk** under *Artifacts*, unzip it and install `app-debug.apk` on your phone (allow *Install unknown apps* when asked), or with the phone plugged in: `adb install app-debug.apk`.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Holding Send does nothing | Type some text first. Holding Send with an empty box records audio, as before. |
| Clock list says *"Could not load… permission-denied"* | Add the rules (step 1) and make sure you're signed in. |
| Message stays *Waiting* after its time | Open the app on the **sender's** phone and check it's online. It goes out within about 20 seconds. |
| Status **Failed: You are no longer a member of this group** | Scheduled group messages only send while you're a member. |
| Everything stopped working after a month | Firestore **test mode** expired. Update your rules (Firestore → Rules). |

## Publishing your app
- Rename it, and replace the WhatsApp logo and colours with your own. Apps that copy WhatsApp's name or branding get rejected by Google Play and Apple.
- Keep the original author's credit (MIT).
