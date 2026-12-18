# Scheduled messages

This adds **scheduled messages** to the WhatsApp clone. Type a message, **press and hold Send**, pick a day and time, and the message is delivered then, even if your phone is off or the app is closed. Messages can repeat daily, weekly on chosen days (Mon–Sun), or monthly. It works in private chats and groups.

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

---

## Setup (Windows, about 20 minutes)

You need the app already working with your own Firebase project. Follow the original `README.md` first: `flutterfire configure`, enable Phone sign-in, and so on.

### 1. Switch Firebase to the Blaze plan
Server jobs that run on a timer need Firebase's **Blaze (pay as you go)** plan. Go to Firebase console → ⚙ → **Usage and billing → Modify plan**. A job that runs once a minute normally stays within the free allowance. Set a **budget alert** (e.g. $5) to be safe.

### 2. Install the Firebase command-line tool (once)
Install **Node.js LTS** from nodejs.org if you don't have it, then in PowerShell:
```powershell
npm install -g firebase-tools
firebase login
```

### 3. Connect this folder to your Firebase project
In PowerShell, inside the project folder (where `firebase.json` is):
```powershell
firebase use --add
```
Pick your project and give it the alias `default`.

### 4. Deploy the server job and database indexes
```powershell
cd functions
npm install
cd ..
firebase deploy --only functions,firestore:indexes
```
- This creates the `dispatchScheduledMessages` function, which runs every minute.
- If the CLI asks whether to delete existing indexes it doesn't know about, answer **No**.
- Index building takes a few minutes. Check it in Firebase console → Firestore → **Indexes**.

### 5. Add the security rules
1. Open `firestore.scheduled.rules` and copy the `match /scheduledMessages/{id} { … }` block.
2. In Firebase console → **Firestore Database → Rules**, paste it inside `match /databases/{database}/documents { … }`, next to your other rules, and click **Publish**.

> If your rules are still in **test mode** (`allow read, write: if request.time < …`), anyone can read and write everything, and these rules add no protection. Write proper rules for the whole app before you publish it.

### 6. Run the app
```powershell
flutter pub get
flutter run
```
This adds one package, `flutter_timezone`, which detects your phone's time zone so repeats keep the same local time.

### 7. Test it
1. Sign in on two phones (or a phone and an emulator) with two accounts.
2. Open a chat, type *Hello from the future*, **hold Send**, and choose a time 2 minutes ahead.
3. Close the app. About a minute after the chosen time, both phones show the message.
4. In Firebase console → **Functions → Logs**, you'll see `Delivering 1 scheduled message(s)`.

---

## How it works

```
App (hold Send) ──writes──▶ Firestore: scheduledMessages/{id}  (status: pending)
                                   │
Cloud Function, every minute ──────┘
  1. finds pending messages whose time has come
  2. claims each one in a transaction (pending → processing), so none is sent twice
  3. writes the chat message exactly as the app does
       private chat: users/{me}/chats/{them}/messages + users/{them}/chats/{me}/messages
                     + both chat-list entries
       group:        groups/{id}/chats/{msg} + the group's last-message fields
  4. in the SAME batch, marks it sent, or moves it to the next repeat time
```

- **Exactly once:** the chat message and the status change are saved together in one batch, so a message is never duplicated or lost. If the job crashes mid-way, the message is re-queued after 10 minutes.
- **Retries:** temporary errors are retried after 2 and 4 minutes. Permanent problems (e.g. you left the group, or the contact deleted their account) mark it **Failed** with the reason, shown in the clock list.
- **Repeats** keep the same local time, including across daylight-saving changes. A monthly message on the 31st goes on the last day of shorter months.
- **Timing:** messages go out within about a minute of the chosen time.

### Files added or changed

| File | What it is |
|---|---|
| `lib/features/scheduled/models/scheduled_chat_message.dart` | Scheduled message, repeat options, first-send calculation |
| `lib/features/scheduled/repository/scheduled_repository.dart` | Save / change / cancel / delete scheduled messages; time zone |
| `lib/features/scheduled/widgets/schedule_sheet.dart` | The *Schedule message* sheet (day, time, repeat, weekdays) |
| `lib/features/scheduled/widgets/scheduled_list_sheet.dart` | Clock button + list of a chat's scheduled messages |
| `lib/features/chat/widgets/bottom_text_field.dart` | *Changed:* hold Send to schedule (private chats) |
| `lib/features/groups/widgets/group_bottom_text_field.dart` | *Changed:* hold Send to schedule (groups) |
| `lib/features/chat/screens/mobile_chat_screen.dart`, `lib/features/groups/screens/group_chat_screen.dart` | *Changed:* clock button in the header |
| `pubspec.yaml` | *Changed:* adds `flutter_timezone` |
| `functions/` | The Cloud Function that delivers messages (TypeScript) + tests (`npm test`) |
| `firestore.scheduled.rules` | Security rules to paste into your project |
| `firestore.indexes.json`, `firebase.json` | Database indexes and deploy settings |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Holding Send does nothing | Type some text first. Holding Send with an empty box records audio, as before. |
| Clock list says *"Could not load… permission-denied"* | Add the rules (step 5) and make sure you're signed in. |
| Messages stay *Waiting* | Check **Functions → Logs** for errors. Make sure the indexes finished building (step 4) and the project is on Blaze (step 1). |
| Logs say *"The query requires an index"* | Run `firebase deploy --only firestore:indexes` again, or open the link in the error to create it. |
| `firebase deploy` says billing is required | Switch to the Blaze plan (step 1). |
| Status **Failed: You are no longer a member of this group** | Scheduled group messages only send while you're a member. |

## Publishing your app
- Rename it, and replace the WhatsApp logo and colours with your own. Apps that copy WhatsApp's name or branding get rejected by Google Play and Apple.
- Keep the original author's credit (MIT).
