# Huushold for iPhone

Huushold is a SwiftUI app based on the Nest screens in [design.pen](design.pen) and the Apple backend in [PLAN.md](PLAN.md). The first build targets iOS 18 and later. It supports one two-person household on each device. Both partners can see the household’s tasks, notes, dates, memories, comments and sent chats. Unsent drafts stay on the device where you started them.

[Welcome](Screenshots/nest-welcome.png) · [Home](Screenshots/nest-today.png) · [Account settings](Screenshots/nest-account.png)

## Run locally

Open [Huushold.xcodeproj](Huushold.xcodeproj), select the **Huushold** scheme and choose an iPhone simulator. Build and run with ⌘R. Xcode 26 or newer is recommended. The generated project is included and has no external package dependencies.

Choose **Explore a sample household** to try Anna and Mikko’s lists. The sample stays local. Tap their avatars and choose **Leave sample household** to start with your own names. Leaving discards changes to the example. Creating a household, editing tasks and lists, and using local suggestions work without an external account.

### Try a complete flow

1. Open **Notes → Christmas 2026 → ⋯ → Ask Huushold → Check the schedule**. Review the proposed cake pickup. Link it to the day, then try **Undo**.
2. Open the Christmas checklist options and choose **Make a copy**. Choose which entries to keep. The copy gets fresh checkboxes. The original stays intact.
3. In **Ask**, choose **Make a packing list**. Review the suggested items, which come from prior trips and saved memories, before creating the note. It's then an ordinary note under **Notes**.
4. Open a task and write a comment in **Discussion**. Then tap **Ask Huushold** and ask “Break it into steps”. Review the proposed steps, apply them and try **Undo**. The comment, question and reply stay together.
5. Paste a checklist from Notes or dictate a task in quick capture. On a supported device, the attachment menu can extract text from a photo or import a UTF-8 text file. Review the text before sending.
6. In **Household**, start a timed cleaning plan, edit a routine or review the week together.

### Sharing the planning

Everything here can also be done by saying it to Ask when an AI is connected. Update the app on both phones at the same time: an older version doesn't know these fields and drops them from a task or routine it edits.

- **Emptying your head**: say everything on your mind at once, hands free. Huushold sorts it into tasks, events, notes and messages, and saves only what you accept.
- **Responsibilities**: each looks after their own, and both always see what's unfinished. Suggestions on Home show where a hand is useful, and **What's heavy this week?** tells the other one what weighs, routines included.
- **Messages together**: both add ideas and edit one text before one of you sends it. Huushold never sends anything by itself.
- **Cleaning plan**: routines on weekdays with reminders, guides for what to use and in which order, things that run out, and ready-made routines such as going through the fridge once a week. **Cleaners and surfaces** tells whether a cleaner suits a surface.
- **Laundry**: one looks after it and the other is asked in at the right moment.
- **Our weeks** and the **briefings**: what got done as a house with lit windows, and the day ahead or tomorrow in a minute, to read or listen to.
- **The home's details**: insurance, bills, contracts and the family's facts, typed in or read from a photo or PDF. The AI sees only names and end days unless you allow more.
- **Who's in this home**: an old iPhone with its own Apple Account can be the kitchen display.

### Try it on Apple Watch

The watch app comes inside the iPhone app and works through it, so the iPhone needs to be paired and have a household and a connected AI. It needs watchOS 11.

1. Connect the iPhone to the Mac. Turn on **Settings → Privacy & Security → Developer Mode** on both the iPhone and the watch. Each one restarts. The watch shows the setting only after Xcode has seen it under **Window → Devices and Simulators**.
2. Run the **Huushold** scheme on the iPhone with ⌘R. If the watch app doesn't appear by itself, install it from the **Watch** app on the iPhone, under **Available Apps**.
3. Open Huushold once on both. On the iPhone, ask something in **Ask** and allow the AI.
4. Hold the Digital Crown, say “Add to Huushold” and answer Siri's question. In Finnish, say “Lisää Huusholdiin” or “Lisää sovellukseen Huushold”.
5. Try it also with the iPhone locked, out of range, and restarted but not yet unlocked.

The button in the watch app does the same without Siri. The iPhone simulator can't show any of this without a paired watch simulator, which needs the watchOS platform from Xcode's settings.

### Languages

The app is in Finnish by default, whatever language the iPhone uses. To use it in English, open iOS **Settings → Huushold → Language**. The widgets and the share sheet follow the next time the app opens.

The texts are in [Localizable.xcstrings](Huushold/Localizable.xcstrings), with the English text as the key, and the default is set in [AppLanguage.swift](Huushold/Share/AppLanguage.swift). When you add a text, build in Xcode so it appears in the catalog, then write its Finnish. `FinnishTests` fails while one is missing. The other tests run in English.

### Use Claude on your Mac while developing

Debug builds can send Ask Huushold to Claude through the `claude` command line on your Mac, with no OpenAI setup. The assistant then works on the board like the OpenAI route: it acts with the app's tools, reads photos and writes the suggestions on Home.

1. In Terminal, run `python3 Tools/claude-bridge.py` from this folder. It listens on `http://127.0.0.1:8787/v1` and uses Sonnet. Add `--model opus` for a different model. It logs each request and the tools Claude calls.
2. In the app, open household settings and turn on **Developer → Use Claude on this Mac**. The row shows whether the bridge is reachable. To switch later, open **…** in Ask, then **Answers from**.

Each round runs one `claude -p` with no built-in tools (only Read, for photos), from an empty folder, and uses the account `claude` is signed in to. To use it from an iPhone on the same Wi-Fi, start the bridge with `--host 0.0.0.0` and put the Mac's address, for example `http://my-mac.local:8787/v1`, in the setting. Anyone on that network can then reach the bridge. Release builds don't offer the setting. `testAskWithClaudeOnThisMac` runs only while the bridge is running.

## Claude from a computer at home

Claude can answer the whole home's questions from a computer that stays at home. It works in every build, needs Python 3 and [Claude Code](https://claude.com/claude-code) signed in on the computer, and uses that account.

1. On the computer, run `python3 Tools/claude-bridge.py --home` in a terminal. It shows a QR code, and the same as one line to type. `Tools/claude-bridge.py` is all it needs, so you can copy just that file there.
2. In the app, open **Household → The home's AI → Pair a computer** and point the camera at the code. Allow the camera and the local network when iOS asks. The pairing reaches the other phone through the household's iCloud sync.
3. To let your own OpenAI key or ChatGPT plan answer when the computer can't be reached, turn on **OpenAI as the spare**. Each phone chooses for itself. Otherwise the iPhone answers by itself then. Every answer says who gave it. Daily suggestions never use the spare.

Keep it running, and the computer awake (the screen may sleep). Started in the background it doesn't print the code. `--home --code` shows it again in a terminal.

- **Mac**: turn on *Prevent automatic sleeping when the display is off* in Energy settings, and make a LaunchAgent in `~/Library/LaunchAgents` with `RunAtLoad`, `KeepAlive` and the arguments `/usr/bin/python3`, `…/Tools/claude-bridge.py`, `--home`, `--claude`, and what `which claude` prints.
- **Linux**: make a user service with `ExecStart=/usr/bin/python3 …/Tools/claude-bridge.py --home --claude …` and `Restart=always` in `~/.config/systemd/user/huushold.service`. Then run `systemctl --user enable --now huushold` and `loginctl enable-linger`. With Avahi running the phones find the computer by name. Without it, give it a fixed address in the router.
- **Windows**: add a task in Task Scheduler that starts at log on and runs `pythonw.exe …\Tools\claude-bridge.py --home`. Claude Code has to be the native `claude.exe`. Allow Python on private networks when the firewall asks.

What to know about its safety:

- It answers only the local network, and only requests with the home's code. The code is in a file only you can read, `~/.config/huushold/home-code` (`%APPDATA%\Huushold` on Windows), and in the household's iCloud records. Unpairing in the app doesn't change it. `--home --code --new-code` makes a new one: restart the bridge and pair again.
- Questions travel as plain HTTP on the home's Wi-Fi, so others on that Wi-Fi could read them. Use it on a network you trust. The phone first checks that the computer knows the code, so it sends nothing to another device with the same name elsewhere. It accepts only `.local` names and private addresses.
- Claude gets no tools on the computer, except reading the photos sent with a question and searching the web. The bridge logs when it was asked and which of the app's tools were used, never what was said.

## Work on the design in HTML

`html/` is the app in HTML with the sample household. Every view works, and nothing needs building.

1. Run `python3 Tools/claude-bridge.py` and open `http://127.0.0.1:8787`. The page reloads when a file in `html/` changes. Opening `html/index.html` straight from the folder also works, without Claude.
2. **App** is one working phone. **Canvas** shows every view and state side by side. Click one to open it in the app. **Full height** shows long pages whole.
3. **Design** changes colours and sizes everywhere at once. **Copy changes** gives them as text for Claude.
4. **Use mock AI** gives ready-made replies in place of an AI, with questions to try: changes with Undo, cards, tables, web finds, a slow answer and errors.
5. **Use Claude** makes Ask, Quick capture and the other AI features answer through the bridge. An OpenAI API key works too: it stays in the browser tab and is sent only to OpenAI. Otherwise the app's local replies answer. Claude uses the account `claude` is signed in to.

`node Tools/html-artifact.mjs` gathers the page into `.build/html-artifact` for use as a Claude artifact, where the mock AI answers.

`CLAUDE.md` says how the HTML follows the app, and `node Tools/check-html.mjs` checks that it does.

## Enable the services

- **[CloudKit setup and device tests](Huushold/CloudKit.md)** cover signing, container registration, household sharing and push updates. On a provisioned iPhone, use the avatars to open household settings and enable iCloud. An existing owner can choose **Restore from iCloud** at first launch. Partners join by opening the owner’s invitation. Accepting an invitation replaces the current board with the invited household. The app writes a protected recovery JSON file in Application Support before replacing a real board. Recovery import is manual in this build.
- **[Sign in with ChatGPT setup](Huushold/ChatGPT.md)** covers the public client, callback domain, authorization and plan consent. The default configuration leaves login inactive until a client and associated domain are supplied. App sign-in and permission to use a ChatGPT plan are separate. After granting plan use, select **Ask → ⋯ → Answers from → ChatGPT plan**. The first request asks for permission to send household context to OpenAI and manage the board. The app does not import ChatGPT history.
- Local values live in the ignored `Config/Local.xcconfig`. Only public identifiers belong there. Do not put an OpenAI API key, OAuth client secret or other credential into the app.

## Implementation and verification

- SwiftData maintains the offline copy. Each device syncs one household zone through a single CloudKit engine. Each list item has its own record. Legacy personal records remain untouched on disk and in iCloud. They stay out of the household board, chats and suggestions. See [the sync notes](Huushold/CloudKit.md) for merge rules and limitations.
- **Notes** is one list of every note, with a pin on each row. Pinned notes come first, and up to three show on Home, where + starts a new pinned one. Notes hold free text, checklist items, tables and sections in any order. Groceries, packing lists, schedules and templates are note types. Every paragraph, item and table syncs as its own record, and table cells merge one by one. Swipe a row to archive or delete it, with Undo. Archived notes are under **N archived** at the end of the page (`NestList.archived`) and turn up in search. In code a note is still a `NestList`.
- **Quick capture** on this iPhone previews the number of tasks to review and offers **Save to household memory**. With a connected assistant, **Sort it out** saves changes immediately and shows them in the general chat with **Undo**.
- **Reminders** are local notifications for the person's own tasks at their due time, scheduled by each iPhone from its copy of the board (the next 60). Turn them off in household settings.
- **Home** shows tasks and due routines separately, with your work first. Each section previews three items, keeps a lone extra row visible and has its own **Show all**. Recent tasks stay visible while you add more. Routine minutes include all due routines. Tap a heading to see its list or a name to open the item. **Done today** keeps both kinds together.
- **Tasks** shows who will get the next task beside **Add a task**. Choose a different person there or filter the list by person. Today’s rows show step progress or a due time when available.
- **Repeating tasks**, set under a task's **Edit** or through Ask, come back when they're finished: a fresh copy with the same steps, due on the next day of its rhythm (`NestTask.next`). The rhythm is in days or calendar months, so a bill due on the 31st goes back to the 31st after February. Reopening the finished one takes the copy away. Choose **Never** or delete the open one to stop it.
- **Credit and thanks** go to whoever did the task, not its owner (`NestTask.completedBy`). Whoever ticks it gets the credit, and the name can be changed on the task's page. **Undo** shows for a few seconds after ticking a task on Home or under Tasks. The other one can say thanks there, or with the heart beside the finished task.
- **Rooms** in Household shows the routines still due today and their estimated minutes, by room and in total. Tap a room to see its routines and owners, tick one off or add another. Household settings shows the whole home's freshness when **Dust on the screen** is on for this iPhone.
- **Weekly check-in** previews the first two turns before enabling a rotation. **Not now** skips this suggestion. **Undo** stays available during the check-in until someone changes or completes the routine.
- **Dates to remember** previews the earliest day a suggestion can appear on Home. The preview updates when you change the date, repetition or lead time.
- **Pause routines** in Household pauses them all, for travelling, illness or a hard week. Days on a pause don't count, so nothing is suddenly late afterwards, and one paused by itself stays paused. A new routine starts fresh and is first due after one round.
- **Widgets:** **Tasks** shows household tasks and routines, what's due first. **Note** shows Groceries, or another note you pick by touching and holding the widget. **Tasks and calendar** takes the full width, in two heights: the next events of the calendars chosen on this iPhone beside the tasks, or above them in the large one. All tick things off without opening the app, and a ticked row stays about ten seconds so it can be taken back (a routine can't be). **Tasks** and **Note** also come for the Lock Screen, where they only show. The app writes a small copy of the household and the next 30 days of events (`WidgetBoard`, without the events' places and notes) to an App Group folder; the database stays in the app's own folder. A tick runs in the app in the background (`TickIntent`), so it's saved and sent to iCloud right away. A partner's change shows once iCloud has woken this iPhone or the app is opened, and a changed event once the app is opened.
- **The home's display:** an old iPhone in the kitchen, with its own Apple account, can show the day to everyone at home: events, one small thing to clean, what each is doing and what waits for a reply. Add it under **Household → Who's in this home**. It belongs to neither one, so a tick on it asks who did it. It needs the family calendar shared with its account, and it goes dark at night. Touch and hold its clock for its own settings. See [CloudKit.md](Huushold/CloudKit.md).
- **Share to Huushold:** share text, a web page, up to four photos or a PDF from another app. The share sheet (`HuusholdShare`) saves it to the App Group folder, and Huushold then suggests tasks and dates to approve. **Save as a note** keeps text as a note instead, with every line of a list as an entry and nothing sent to OpenAI when chosen in the share sheet. Up to 60,000 characters are kept (`SharedItem.textLimit`), and Huushold says so when something was longer. Nothing is added before you choose, and what was shared is deleted from the folder once it's added or discarded. Suggestions come from OpenAI if you've agreed to it in Ask, otherwise from the dates in the text (`SharedFinder`), with the text in photos read on the iPhone. An event goes to the calendar chosen in settings; without one it becomes a task. Mail has no share button for a whole message: select the text and share that.
- **Suggestions** are always at the end of Home, with **No suggestions** when there's nothing to bring up. **Refresh** looks again, with the connected AI too when daily suggestions are on. If that fails, what was there stays. They bring up birthdays, the car inspection, insurance renewals, passports and school holidays early enough to act on, at most two a day. One tap makes a task with an owner: a birthday without a task for the gift says so and offers “Figure out a gift”. The dates are ones saved under **Household → Dates to remember** or through Ask (`KeyDate`), and ones recognised in the chosen calendars and in memories (`Horizon`). A date with a matching task isn't brought up. Huushold skips your own birthday. Both partners can see any task created from a suggestion, including birthday preparations. School holidays aren't built in, because they differ by town.
- **Daily suggestions** let the connected AI look too, once turned on. Once a day, and when the app is opened with new shared tasks, it gets in the background the shared notes, tasks, memory, dates and four months of calendar (`AheadWriter`), plus what this iPhone counts from them (`Signs`): tasks put off again and again, events that overlap, routines that never keep their rhythm and groceries usually bought by now. It suggests up to three things a day: a task for one of the two, or a ready change (`IdeaChange`) such as adding what's missing to the shopping note, moving, splitting or dropping a stuck task, or making a note. The app words each change itself, checks it against the household when it's shown and again when it's tapped, and makes it with Ask's tools, so it's in History and has Undo. Each suggestion must name the event or record it comes from. **Refresh** on Home and **Dates → Look again now** ask once more. Suggestions make tasks and changes in place, and never open Ask.
- **The archive** is what the AI learns from. Ask Huushold and the daily look get the archived notes in brief: when each was in use, what was ticked and what was left undone. A new packing list can start from an earlier trip, last year's Christmas note and the tasks done for it come up again when Christmas is at most 60 days away (`Signs.lead`), once a year, and finished shopping notes count towards what's usually bought. Use **Exclude from suggestions** to leave an archived note out of these summaries. The daily look also gets the last twenty suggestions you took and the last twenty you turned down. Each phone asks for itself, so both partners can get a similar suggestion until one acts on it.
- **Siri** can add a reminder, add to a note and read what's due today without opening the app, so the same actions are meant to work through a HomePod. They use household items only, because anyone in the room can hear the answer. Try “New Huushold reminder”, “Add to Groceries in Huushold” and “What's on today in Huushold”.
- **On Apple Watch**, hold the Digital Crown, say “Add to Huushold” and then anything at all. The watch app (`HuusholdWatch`) saves the words, opens and sends them to the iPhone (`WatchLine`, `PhoneLink`), and the connected AI does what you asked, as when the middle button is held (`WatchDesk`). The watch shows the changes with **Undo**, or the AI's question. Each thing said is done only once, however many times it arrives. Out of the iPhone's reach it waits on the watch. Without a connected AI, or if the AI can't be reached, it waits on the iPhone's Home. The watch has no copy of the household and no key. So that this works while the iPhone is locked, the OpenAI key and the ChatGPT connection can be read after the iPhone's first unlock since a restart when the watch app is installed, and otherwise only while it's unlocked (`SecretAccess`).
- **Calendar** shows the full event count above each agenda, even when the grid shows only three dots. Event comments stay in Huushold and sync to the partner, whose phone shows them when the same event is in a selected calendar. **Open Ask** prepares a draft in a fresh chat with the event title and time. Both partners can see the question once it’s sent. Event comments are excluded from the assistant's calendar context.
- Ask Huushold can add calendar events, once or repeating, to the calendars chosen in settings. It can't change or delete existing events. Undo under the reply removes what it added. In replies, tasks, notes, events and other records show as rows. They open on top of the chat, so closing them returns to it.
- **Hold the middle button** in the bar to speak. The words appear as you talk, recognised on the iPhone. Let go and the text goes to the connected AI, which does what you asked right away: adds, changes or finishes things, answers a question or looks something up. The question and reply appear in the general household chat. Changes come with **Undo**. The sound itself never leaves the iPhone. Without a connected AI, or if it can't be reached, Huushold suggests tasks, events, things for a note and memories to approve. Slide away to cancel. A tap opens Quick capture as before.
- **Empty your head:** while holding the middle button, slide up to lock the recording, or open it from Quick capture. Speak for as long as you like, with pauses, or type. **That’s everything** sorts it into tasks, events, notes, message drafts, routines and dates, with the connected AI or on the iPhone. Nothing is saved before **Save**, and it can be undone. Closed before that, it waits on Home.
- **Task discussions** show household comments, questions and Huushold’s replies together in time order. Tap **Ask Huushold** or type `@Huushold` to invite the assistant for one message. Ordinary messages never start an AI request. Recent comments can be included as context when someone asks a question. Either partner can review a proposed set of steps or due date and undo it. **Delete AI messages** keeps the comments.
- **Ask** keeps its place when you switch tabs. **Chats** lists the general chat, any topics you start with **New chat**, and conversations about notes and tasks. A new topic takes its name from the first question unless you rename it. Unsent text and photos stay in memory on this device for the current household session, separately for each topic, note and task. Draft task comments stay in **Discussion**. Deleting a message, a question with its answer, or a whole chat affects both partners and offers **Undo**. If a note or task is deleted, its AI messages move to the general chat.
- Ask Huushold can **search the web** with ChatGPT, an OpenAI key or Claude on the Mac. The search is a separate request that gets only the search text, not the household's data, and has no access to the tools that change the board. Any web link alone on a line in a reply is a card (`WebLink`, `WebCard`) that opens the page and can be saved to a task or note, shared, or turned down so it isn't suggested again. Card pictures come straight from each site to this iPhone. For second-hand things in Finland, cards also open Tori's and Vinted's own search, which the web search can't read.
- Ask uses local logic for common list and schedule actions and can use the on-device Foundation Models framework for free-form questions on supported devices. ChatGPT uses an optional direct streaming connection with user authorization. Review cards require confirmation. This build has no hosted AI allowance, billing service or external MCP service.
- Calendar export opens the system editor for an individual event. Automatic calendar mirroring, shared Live Activities, full Notes synchronization and the remaining roadmap features are outside this first version.
- Run the full suite with ⌘U. Unit tests cover Notes parsing, chat and draft isolation, legacy record handling, suggestion approval, undo, local persistence, concurrent edits and authentication checks. UI tests use an isolated in-memory household. Live CloudKit sharing, provider callbacks, speech recognition and on-device model availability require separate device checks.
- Edit `project.yml` to change targets or source membership, then run `xcodegen generate`. Preserve the ignored local configuration. The HTML version in `html/` follows the app (see above). The earlier HTML prototypes (`Huushold.html`, `prototype/`) and the editable design are separate and not kept up to date.

## License

The code is under the [MIT License](LICENSE). The bundled fonts (Bricolage Grotesque, DM Sans and Source Serif 4) and the Lucide icons keep their own licenses, which are next to them in `Huushold/Resources`, `html/fonts` and `prototype/assets`.
