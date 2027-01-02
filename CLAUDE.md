# Huushold

A native iOS app (SwiftUI) for two people running a home, with a widget, a share extension and an Apple Watch app. `README.md` covers setup, features and tests.

## The HTML version always follows the app

`html/` is a 1:1 working copy of the app in HTML, used to look at and try out the design. **Any change to a view, its behaviour, its texts, its colours, its sample data or the AI's instructions and tools is finished only when `html/` has the same change.** Do both in the same commit, without being asked.

1. Change the Swift code and the matching HTML:

   | In the app | In `html/` |
   |---|---|
   | `UI/Palette.swift`, `UI/Style.swift` | the values at the top of `app.css`, shared parts in `ui.js` |
   | Home, tasks, calendar, dates, Quick capture | `views-home.js` |
   | Responsibilities, where a hand is useful, what’s heavy (`UI/DutyViews`, `Core/Helping`) | `views-help.js` |
   | Cleaning plan, guides, cleaners, routine reminders (`UI/CleaningViews`, `Core/RoutineNotices`, `Core/ReadyRoutines`) | `views-clean.js` |
   | Messages written together (`UI/LetterViews`, `Ask/LetterWriter`) | `views-letters.js` |
   | Laundry (`UI/LaundryViews`, `Core/LaundryWork`) | `views-laundry.js` |
   | The week as a house, briefings (`UI/WeekViews`, `UI/BriefingViews`) | `views-week.js` |
   | Emptying your head (`UI/DumpView`, `Ask/DumpSorter`) | `views-dump.js` |
   | Insurance, bills, contracts, people’s facts (`UI/HomeDetailsViews`, `Ask/AffairReader`) | `views-details.js` |
   | The home’s display and who’s in the home (`UI/DisplayViews`) | `views-display.js` |
   | The home’s AI (`UI/HomeAIViews`, `Ask/HomeClaude`) and `Tools/claude-bridge.py --home` | `views-homeai.js` |
   | `Lists/` | `views-notes.js` |
   | Household, settings, history, `Identity/`, `Dev/`, sharing, welcome, widgets, share extension | `views-household.js` |
   | Ask, replies, cards, chats | `views-ask.js` |
   | `HuusholdWatch/`, `Huushold/Watch/` | `views-watch.js`. What the watch app doesn't have yet is marked `planned` in `screens.js` |
   | `Ask/Agent.swift` (what each tool does), `AgentClient`, `AheadWriter`, web search | `ai.js` |
   | New AI tools, reply cards or errors worth trying without an AI | `mock.js`, the made-up AI and its example questions |
   | `Core/` (what things do, dates, suggestions, local replies) | `store.js`, `core.js` |
   | `Core/Examples.swift` and other sample data | `data.js` |

2. For a new or removed view or state, add it to or remove it from `html/screens.js`. The canvas and the list are made from that file, so **every view and every state worth seeing (empty, loading, failed, long, asking permission) must be there**, with the names of its SwiftUI views.
3. After changing `Localizable.xcstrings`, the AI's instructions or its tools, run:

   ```bash
   node Tools/html-strings.mjs
   ```

   It writes `html/strings.js` and `html/prompts.js`. Never edit those two by hand.
4. Always finish with:

   ```bash
   node Tools/check-html.mjs
   ```

   It needs only Node. It fails when a SwiftUI view is missing from the canvas, when texts, instructions or colours differ, or when a view doesn't draw in Finnish and English. It can't see layout or behaviour, so compare those yourself, in the browser when you can.

### Trying a design first in HTML

When asked to try something out, change only `html/` and say that the app doesn't have it yet. Put its views in a **Draft** group at the end of `html/screens.js` with `draft(…)`, and its code and texts in `views-draft.js`, so the ordinary views stay the same as the app. The **Draft** button opens `DRAFT` in `screens.js`: the list of ideas (Ideat), where each can be looked at and ticked. Add new drafts to `IDEAS` in `views-draft.js`. Everything open on one page (Kaikki keskeneräinen, `views-open.js`) is there now. Once it's approved, write the same into SwiftUI. Text pasted from **Copy changes** in the page lists design values to change in both `Palette.swift` or `Style.swift` and `html/app.css`.

### Looking at it

`python3 Tools/claude-bridge.py` serves the page at `http://127.0.0.1:8787` and lets it use Claude. It reloads by itself when a file changes. `html/#view-<id>` opens one view and `html/#canvas-<id>` shows it on the canvas, with ids from `screens.js`. `?lang=en` or `?lang=fi` sets the language.

### The copy on claude.ai

The page is also a private artifact. Its link and slug are in `CLAUDE.local.md`, which is git-ignored: never put them in a committed file. It answers with the mock AI and doesn't update by itself. After a change to `html/`, when the artifact tools are there:

1. Run `node Tools/html-artifact.mjs`. It writes `.build/html-artifact` and lists its files.
2. Update the same artifact with the changed files, by their paths in that folder. Never make a new artifact, and never change who can see it.

If the link or the tools aren't there, or the artifact isn't yours to update, say that it's still the older version.

### How the HTML is written

- Plain scripts, no build step and no packages. It must also open straight from the folder.
- Every text of the app goes through `L('key')`, or `T('key')` inside markup, with the same key as in Swift. `S('English', 'Finnish')` is only for words that belong to iOS.
- Escape anything typed by a person or an AI with `esc()`.
- Colours and shared sizes come from the variables in `app.css`, never from a value written in a view.
- Taps have names (`tap(…, 'task.open')`) for tests and for `screens.js`. Use the app's accessibility identifier where it has one.
- Sample data only. Never put a real household, an API key or another secret in these files.

`Huushold.html`, `prototype/` and `design.pen` are earlier designs. Leave them as they are.
