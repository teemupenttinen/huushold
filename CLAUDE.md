# Huushold

A native iOS app (SwiftUI) for two people running a home, with a widget and a share extension. `README.md` covers setup, features and tests.

## The HTML version always follows the app

`html/` is a 1:1 working copy of the app in HTML, used to look at and try out the design. **Any change to a view, its behaviour, its texts, its colours, its sample data or the AI's instructions and tools is finished only when `html/` has the same change.** Do both in the same commit, without being asked.

1. Change the Swift code and the matching HTML:

   | In the app | In `html/` |
   |---|---|
   | `UI/Palette.swift`, `UI/Style.swift` | the values at the top of `app.css`, shared parts in `ui.js`, and their board in `design-system.js` |
   | Home, tasks, calendar, dates, Quick capture | `views-home.js` |
   | `Lists/` | `views-notes.js` |
   | Household, settings, history, `Identity/`, `Dev/`, sharing, welcome, widgets, share extension | `views-household.js` |
   | Ask, replies, cards, chats | `views-ask.js` |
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
4. Always finish with these. The first says that `html/` now has every change made in Swift, or doesn't need it:

   ```bash
   node Tools/html-synced.mjs --done
   node Tools/check-html.mjs
   ```

   They need only Node. The check fails when a Swift file has changed since `--done`, when a SwiftUI view is missing from the canvas, when texts, instructions or colours differ, or when a view doesn't draw in Finnish and English. It can't see layout or behaviour, so compare those yourself, in the browser when you can.

The `sync-canvas` skill (`.claude/skills/sync-canvas/SKILL.md`) has the steps for both directions. `Tools/claude-bridge.py` gives the same skill to Claude when someone presses **Make the change** in a note on the canvas, and when Swift code is edited while it runs. If the bridge is running with its own syncing while you change Swift code, it may update `html/` at the same time, so look at the files again before you edit them.

### Notes from the canvas

`canvas-notes/` has the notes written on the canvas, one Markdown file each. Read them when asked about notes or feedback on the design. The skill says how to answer in them. The canvas shows changes to the files by itself.

### Merge conflicts

Pick the same version in Swift and in `html/`. The canvas does both at once, whole or part by part (`Tools/canvas_merge.py`, `Tools/canvas_parts.py`, `html/merge.js`). By hand, never merge `strings.js`, `prompts.js` or `Tools/html-synced.json`: take either version, then run the three scripts above. What was picked on the canvas, and what was left out, is in `canvas-notes/merges/`: read it before changing back something a merge decided.

### Trying a design first in HTML

When asked to try something out, change only `html/` and say that the app doesn't have it yet. Once it's approved, write the same into SwiftUI. Text pasted from **Copy changes** in the page lists design values to change in both `Palette.swift` or `Style.swift` and `html/app.css`.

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
