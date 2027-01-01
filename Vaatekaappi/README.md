# Vaatekaappi

An iPhone app, in Finnish, for cataloguing children's clothes and seeing what a child still needs. It is separate from Huushold: its own Xcode project, data and AI settings. It needs iOS 18 and has no packages.

Open `Vaatekaappi.xcodeproj` in Xcode 16 or newer, choose your team under **Signing & Capabilities** and run on an iPhone. The simulator has no camera, so choose photos there instead.

1. Add a child with a clothing size and a shoe size.
2. On the Mac, run this from the root of the repository. It needs the `claude` command, signed in:

   ```bash
   python3 Tools/claude-bridge.py --host 0.0.0.0
   ```

   In the app, open the menu with the child's name, then **Lapset ja asetukset**. Type the Mac's name, such as `my-mac.local`, and tap **Kokeile yhteyttä**. `scutil --get LocalHostName` in Terminal gives the name without `.local`. Allow the local network when iOS asks.
3. **Vaatteet → +** takes photos one after another. The AI recognises every garment in each photo. Check what it found and save.
4. **Ostettavat** compares the clothes that fit with what a child needs in the season, in this size or the next one. **Mitä kannattaa ostaa?** asks the AI for its view.
5. **Mittaa koko**, in the same menu, takes the height and foot length and works out the sizes. The app reminds you to measure every two weeks or once a month, chosen for each child.
6. **Listat** gathers clothes into lists of your own.

## How it works

- `Core/Clothing.swift` is the catalogue of clothes. The AI must choose from it, and **Muu vaate** takes the rest. Never change an id, since it's saved with each garment.
- `Core/Needs.swift` has the suggested numbers by size and season. They are our own estimates, not an official recommendation, and each can be changed per child in the app. The shopping list is counted on the iPhone and works without the AI.
- `Core/Growth.swift` turns measurements into sizes and plans the notifications: the measuring days, and one when the clothes are about to become too small. Growth comes from measurements at least four weeks apart, otherwise from a rough typical rate. They are local notifications, so the Mac and the AI aren't needed.
- `AI/Requests.swift` has the instructions and JSON schemas. The suggested OpenAI model is the same as Huushold's.
- `AI/AIService.swift` sends the requests to the bridge on the Mac, which runs Claude, or to OpenAI with the person's own key if that is chosen in the settings. The bridge works only while the Mac is awake and the iPhone is on the same Wi-Fi. Anyone on that network can reach it, so use `--host 0.0.0.0` only on a network you trust.
- Photos go to the chosen AI for recognition. The advice gets the child's age and sizes and a list of clothes, without photos or names. An OpenAI key stays in the Keychain of the iPhone.
- Everything else is in files on the iPhone. There is no syncing between phones.
