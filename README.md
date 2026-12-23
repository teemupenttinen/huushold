# Huushold for iPhone

Huushold is a SwiftUI app based on the Nest screens in [design.pen](design.pen) and the Apple backend in [PLAN.md](PLAN.md). The first build targets iOS 18 and later. It supports one two-person household on each device.

[Welcome](Screenshots/nest-welcome.png) · [Today](Screenshots/nest-today.png) · [Lists](Screenshots/nest-lists.png) · [Ask Huushold](Screenshots/nest-ask.png) · [Review a change](Screenshots/nest-review.png) · [Private ideas](Screenshots/nest-private.png) · [Task complete](Screenshots/nest-completion.png) · [Account settings](Screenshots/nest-account.png)

## Run locally

Open [Huushold.xcodeproj](Huushold.xcodeproj), select the **Huushold** scheme and choose an iPhone simulator. Build and run with ⌘R. Xcode 26 or newer is recommended. The generated project is included and has no external package dependencies.

Choose **Explore a sample household** to try Anna and Mikko’s lists. The sample stays local. Tap their avatars and choose **Leave sample household** to start with your own names. Leaving discards changes to the example. Creating a household, editing tasks and lists, and using local suggestions work without an external account.

### Try a complete flow

1. Open **Notes → Christmas 2026 → ⋯ → Ask Huushold → Check the schedule**. Review the proposed cake pickup. Link it to the day, then try **Undo**.
2. Open the Christmas checklist options and plan next Christmas. Choose which entries to keep. The copy gets fresh checkboxes and updated weekdays. The original stays intact.
3. Choose **Notes → ⋯ → Packing lists → New packing list**. Describe a winter road trip with Ella. Review items from prior trips, travel basics and approved memories. Adjust the selections before creating the list.
4. Open **Ask → Private** and plan a surprise. Save the suggestion to **Gift ideas**. Switch to **Household** to verify the private message is absent.
5. Paste a checklist from Notes or dictate a task in quick capture. On a supported device, the attachment menu can extract text from a photo or import a UTF-8 text file. Review the text before sending.
6. In **Home**, start a timed cleaning plan or edit a routine. In **Areas**, offer a handover and review the week together.

### Use Claude on your Mac while developing

Debug builds can send Ask Huushold to Claude through the `claude` command line on your Mac, with no OpenAI setup. The assistant then works on the board like the OpenAI route: it acts with the app's tools, reads photos, writes the briefing and suggests memories.

1. In Terminal, run `python3 Tools/claude-bridge.py` from this folder. It listens on `http://127.0.0.1:8787/v1` and uses Sonnet. Add `--model opus` for a different model. It logs each request and the tools Claude calls.
2. In the app, open household settings and turn on **Developer → Use Claude on this Mac**. The row shows whether the bridge is reachable. Ask Huushold then shows **Using Claude on this Mac**.

Each round runs one `claude -p` with no built-in tools (only Read, for photos), from an empty folder, and uses the account `claude` is signed in to. To use it from an iPhone on the same Wi-Fi, start the bridge with `--host 0.0.0.0` and put the Mac's address, for example `http://my-mac.local:8787/v1`, in the setting. Anyone on that network can then reach the bridge. Release builds don't offer the setting. `testAskWithClaudeOnThisMac` runs only while the bridge is running.

## Enable the services

- **[CloudKit setup and device tests](Huushold/CloudKit.md)** cover signing, container registration, private storage, sharing and push updates. On a provisioned iPhone, use the avatars to open household settings and enable iCloud. An existing owner can choose **Restore from iCloud** at first launch. Partners join by opening the owner’s invitation. Accepting one replaces the current shared board and keeps personal records separate. The app writes a protected recovery JSON file in Application Support before replacing a real board. Recovery import is manual in this build.
- **[Sign in with ChatGPT setup](Huushold/ChatGPT.md)** covers the public client, callback domain, authorization and plan consent. The default configuration leaves login inactive until a client and associated domain are supplied. App sign-in and permission to use a ChatGPT plan are separate. After granting plan use, select **Use ChatGPT plan** in the menu above the Ask composer. Inspect or edit the data sent to OpenAI before each request. The app does not import ChatGPT history.
- Local values live in the ignored `Config/Local.xcconfig`. Only public identifiers belong there. Do not put an OpenAI API key, OAuth client secret or other credential into the app.

## Implementation and verification

- SwiftData maintains the offline copy. Explicit CloudKit record-zone change feeds and subscriptions handle synchronization. Each list item has its own record. Shared and personal rows go to separate zones. See [the sync notes](Huushold/CloudKit.md) for merge rules and limitations.
- **Notes** is one list of every note, with a pin on each row. Pinned notes come first, and up to three show on Today. Notes hold free text, checklist items, tables and sections in any order. Groceries, packing lists, schedules and templates are note types. Every paragraph, item and table syncs as its own record, and table cells merge one by one. In code a note is still a `NestList`.
- **Reminders** are local notifications for the person's own tasks at their due time, scheduled by each iPhone from its copy of the board (the next 60). Turn them off in household settings.
- **Siri** can add a reminder, add to a note and read what's due today without opening the app, so the same actions are meant to work through a HomePod. They use household items only, because anyone in the room can hear the answer. Try “New Huushold reminder”, “Add to Groceries in Huushold” and “What's on today in Huushold”.
- Ask Huushold can add calendar events, once or repeating, to the calendars chosen in settings. It can't change or delete existing events. Undo under the reply removes what it added. Comments on an event are kept in Huushold only and sync to the partner, whose phone shows them if the same event is in one of their chosen calendars. In replies, tasks, notes, events and other records show as rows. They open on top of the chat, so closing them returns to it.
- **Ask** is a page in the tab bar and keeps its place when you switch tabs. A note’s menu, the briefing and calendar events open a chat over the page you're on instead. Ask has a general chat, as many more as you start with **New chat**, and one chat per note and task, each shared with the household or private. A new chat is named after its first question, or whatever you rename it to, and Huushold follows only the chat it's asked in. A task's or note's chat is also at the end of its own page. The list button on **Ask** (**Chats** in the pop-up) shows them all. A message, a question with its answer, or a whole chat can be deleted, with Undo; in a shared chat it goes for both. Huushold reads only the open chat’s earlier messages. If a list or task is deleted, its messages move to the general chat.
- Ask Huushold can **search the web** with ChatGPT, an OpenAI key or Claude on the Mac. The search is a separate request that gets only the search text, not the household's data, and has no access to the tools that change the board. Any web link alone on a line in a reply is a card (`WebLink`, `WebCard`) that opens the page and can be saved to a task or note, shared, or turned down so it isn't suggested again. Card pictures come straight from each site to this iPhone. For second-hand things in Finland, cards also open Tori's and Vinted's own search, which the web search can't read.
- Ask uses local logic for common list and schedule actions and can use the on-device Foundation Models framework for free-form questions on supported devices. ChatGPT uses an optional direct streaming connection with user authorization. Review cards require confirmation. This build has no hosted AI allowance, billing service, background AI processing or external MCP service.
- Calendar export opens the system editor for an individual event. Automatic calendar mirroring, widgets, shared Live Activities, full Notes synchronization and the remaining roadmap features are outside this first version.
- Run the full suite with ⌘U. Unit tests cover Notes parsing, date rollover, scope isolation, suggestion approval, undo, local persistence, concurrent edits and authentication checks. UI tests use an isolated in-memory household. Live CloudKit sharing, provider callbacks, speech recognition and on-device model availability require separate device checks.
- Edit `project.yml` to change targets or source membership, then run `xcodegen generate`. Preserve the ignored local configuration. The supplied HTML prototypes and editable design remain separate from the native target.
