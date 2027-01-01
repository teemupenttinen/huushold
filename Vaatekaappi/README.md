# Vaatekaappi

An iPhone app, in Finnish, for cataloguing children's clothes and seeing what a child still needs. It is separate from Huushold: its own Xcode project, data and OpenAI key. It needs iOS 18 and has no packages.

Open `Vaatekaappi.xcodeproj` in Xcode 16 or newer, choose your team under **Signing & Capabilities** and run on an iPhone. The simulator has no camera, so choose photos there instead.

1. Add a child with a clothing size and a shoe size.
2. Open the menu with the child's name, then **Lapset ja asetukset**, and save an OpenAI key.
3. **Vaatteet → +** takes photos one after another. The AI recognises every garment in each photo. Check what it found and save.
4. **Ostettavat** compares the clothes that fit with what a child needs in the season, in this size or the next one. **Mitä kannattaa ostaa?** asks the AI for its view.
5. **Listat** gathers clothes into lists of your own.

## How it works

- `Core/Clothing.swift` is the catalogue of clothes. The AI must choose from it, and **Muu vaate** takes the rest. Never change an id, since it's saved with each garment.
- `Core/Needs.swift` has the suggested numbers by size and season. They are our own estimates, not an official recommendation, and each can be changed per child in the app. The shopping list is counted on the iPhone and works without the AI.
- `AI/Requests.swift` has the instructions and JSON schemas. The suggested model is the same as Huushold's.
- Photos go to OpenAI for recognition, with `store: false`. The advice gets the child's age and sizes and a list of clothes, without photos or names. The key stays in the Keychain of the iPhone.
- Everything else is in files on the iPhone. There is no syncing between phones.
