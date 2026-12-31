---
name: sync-canvas
description: Keeps Huushold's SwiftUI app and its HTML version (html/, the design canvas) the same, in both directions. Use after any change to the app's Swift views, texts, colours, sample data or behaviour, when Tools/check-html.mjs says html/ is behind the app, when asked to sync the canvas, when a change or a copied note comes from the canvas and has to reach the app, and when asked to read, answer or carry out the notes in canvas-notes/.
---

# Keep the app and the canvas the same

The app is SwiftUI (`Huushold/`, `HuusholdWidget/`, `HuusholdShare/`). `html/` is its 1:1 copy, shown on the design canvas. `CLAUDE.md` says which Swift file matches which HTML file and how the HTML is written. Follow it.

## From the app to the canvas

1. Find what changed. `node Tools/html-synced.mjs` lists the Swift files changed since `html/` was last in step and shows how. When the changes are already given to you, start from them.
2. For each change, decide whether someone using the app would see or notice it. Look, layout, texts, behaviour, sample data and the AI's instructions count. Refactoring, comments, syncing and logging don't.
3. Make the same change in the matching file of `html/`. Read how the view is drawn there now, change only what the Swift change calls for, and leave the Swift code alone.
4. For a new or removed view or state, update `html/screens.js`.

## From the canvas to the app

1. The note names a view, its SwiftUI views and the part that was picked. Read both versions of that part first.
2. Make the change in `html/` and the same change in SwiftUI. Use the values in `Palette.swift` and `Style.swift`, and change those only when the request is about the whole app. Follow the Swift code around it.
3. If the request says to try something, or to change only the canvas, change only `html/` and say that the app doesn't have it yet.
4. A new text needs an entry in `Huushold/Localizable.xcstrings`, with its Finnish.

## Notes in canvas-notes/

This is for work in the whole project. When the canvas itself runs you, the note is already given to you and the answer is saved for you, so leave these files alone.

Each file is one note. `view` at the top is the id in `html/screens.js`, `part` is what was picked, and `at` is its place in the view. The conversation follows under `## You` and `## Claude`. A note whose last part is `## You` has no answer yet. Many notes are only thoughts, so change something only when the person you work for asks you to carry notes out.

To answer, add to the end of the file and leave the rest as it is:

```markdown
## Claude

What you did or found, briefly.

Changed: `html/app.css`, `Huushold/UI/Style.swift`
```

Leave out the last line when no file changed. A new note needs only `view: home` between two `---` lines and a `## You` or `## Claude` part. Name it with lowercase letters, numbers and hyphens. Delete a note only when asked.

`canvas-notes/merges/` isn't notes: it has what was picked in each merge conflict on the canvas, with both versions. Read it to see which version was kept, and leave the files as they are.

## Finish

Never edit `html/strings.js`, `html/prompts.js` or `Tools/html-synced.json` by hand. When you can run commands:

```bash
node Tools/html-strings.mjs            # after changes to texts or to the AI's instructions
node Tools/html-synced.mjs --done      # only once html/ really has every listed change, or needs none
node Tools/check-html.mjs
```

The check can't see layout or behaviour, so look at the view too when you can. Swift can only be built on a Mac with Xcode. If you didn't build it, say so.
