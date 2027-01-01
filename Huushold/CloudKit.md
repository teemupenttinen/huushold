# Huushold on iCloud

The simulator configuration keeps the app local. A signed device build can opt in to CloudKit. Huushold uses the iPhone’s iCloud account for storage and sharing independently of any connected AI account.

## Set up the app

1. Pick a unique bundle ID and an Apple Developer team that can enable iCloud and Push Notifications. Put your values in the ignored `Config/Local.xcconfig` file.

   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   HUUSHOLD_BUNDLE_ID = com.yourcompany.Huushold
   ```

2. In Xcode, confirm **Signing & Capabilities** includes iCloud with CloudKit and select or register the matching container, such as `iCloud.com.yourcompany.Huushold`. The app’s entitlements and `HuusholdCloudContainer` must resolve to the same ID. Enable Push Notifications and Background Modes → Remote notifications. The app already declares `CKSharingSupported`. The app, its widgets and its share sheet share an App Group, `group.` followed by the bundle ID: register it for the **Huushold**, **HuusholdWidget** and **HuusholdShare** targets, or let automatic signing do it.
3. Use a development build on an iPhone signed in to iCloud with iCloud Drive and iCloud Keychain enabled. Create a household, enable iCloud sync, then add a checklist. Inspect the development environment in [CloudKit Console](https://icloud.developer.apple.com/). Huushold creates a `HuusholdRow` record type with an encrypted Bytes field named `body`. Leave this field encrypted. See [Apple’s encrypted field guide](https://developer.apple.com/documentation/cloudkit/encrypting-user-data).
4. Verify the two-device scenarios below, then [deploy the schema to production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) before distributing through TestFlight or the App Store.

## What syncs

Each device keeps an offline copy in SwiftData and runs one [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine) for the active household. Both partners work in the same record zone.

| Role | CloudKit database | Zone | Local engine state in Application Support |
| --- | --- | --- | --- |
| Owner | Private | The owner’s `Household` zone | `HuusholdSync-private.plist` |
| Participant | Shared | The owner’s invited zone | `HuusholdSync-shared.plist` |
| The home’s display | Shared | The owner’s invited zone | `HuusholdSync-shared.plist` |

The owner invites the other member through a read-write [CKShare](https://developer.apple.com/documentation/cloudkit/ckshare). The device remembers the selected owner and account. A changed account or inaccessible share pauses sync. Joining starts with a download so the previous local household cannot be uploaded to the invited zone.

Huushold queues edits as they are saved. The engine handles push notifications, retries and back-off. Saved change tokens let the next launch fetch only new changes. Each row keeps the record’s system fields, including its change tag, and the payload iCloud last confirmed. A previously synced device can start offline and send queued edits when it reconnects.

### The home’s display

An old iPhone on the wall can join the same share as a third participant, with its own Apple account. To CloudKit it’s a participant like the partner, with read and write access. What makes it the display is kept on that phone (`NestStore.isDisplay`), and the home’s choices for it are in the `setup` record (`HomeSetup.Display`).

- Only the owner can invite it, from **Household → Who’s in this home**. The invitation asks whether the phone is the home’s display or an adult’s. When somebody besides the owner has already joined, the display is the first choice.
- It’s nobody: it has no tabs, Ask, capture, reminders or widget content, and a tick on it asks who did it. History names that person.
- Events aren’t synced by Huushold. Share the family calendar with the display’s Apple account in the Calendar app, then choose it on the display: touch and hold the clock.
- After **Remove the display** on any phone, the display leaves the share by itself the next time it’s online. This doesn’t revoke its access. If the phone is lost or sold, the owner also has to remove its account where sharing is managed in Household settings.

### Earlier versions

Earlier versions could store personal records. This version leaves those records untouched on disk and in old iCloud zones. It neither creates nor syncs a `Personal` zone. Legacy personal rows stay out of the active board, History, chats and suggestions. A valid household row with the same UUID remains visible and continues to sync under its household key.

### Merging changes and restoring an edit

- Incoming edits and rejected saves merge on the main actor against the current local rows, using the last confirmed version as the base. Edits made during a save stay queued for the next send.
- Changes to different fields survive together. For example, one partner can move a due date while the other renames the task. Task steps merge individually. A tick or an uncheck stands unless both partners changed it.
- When both partners edit the same field, the newer edit wins. The device that merged shows a notice. A household History entry keeps the other version so either partner can restore the affected fields. Restoring leaves unrelated edits in place. If an edit conflicts with a deletion, or the record was deleted later, restoring brings back the entire record.
- Each list entry has a stable sort key. Moving or inserting one entry rewrites only that record. Two entries inserted at the same spot on different phones sort by ID on both devices.
- **History** records who changed a household item, what changed and when. A `history` record can include the before and after versions up to 64 KB each. Quick edits to the same record by the same person within two minutes become one entry. History keeps up to 1,000 entries for 180 days. Earlier versions for restoring are kept for 30 days and up to 2 MB in all. Older entries keep their descriptions. Open **Household settings → History** or use the History button on a task or note to restore an earlier version.
- Deletions leave empty markers so a delayed device cannot restore an older version. After 30 days a marker is deleted from iCloud. A device that was offline longer sees the record disappear.
- Unreadable records stay untouched. List entries that arrive before their list wait for it to arrive. A record larger than about 900 KB stays on the iPhone and appears in Settings while the rest keep syncing.

### Leaving or resetting a household

If you delete Huushold’s iCloud data in Settings, sync turns off and the iPhone keeps its local copy. Turning sync back on uploads it again. After an encryption-key reset during account recovery, the app uploads the copy automatically.

A participant can leave in household settings. The app also prompts them to leave if the owner stops sharing. Leaving removes the shared zone from the participant’s shared database. If the participant keeps a copy, they become the owner of a new household in their private database. The new zone uses `Household-<id>` to avoid mixing with an older household, and the new owner can invite someone. The participant can also remove the household from the iPhone.

## Check on two iPhones

1. Install the same build with different iCloud test accounts. On A create a household, enable sync and invite B. On B create a separate note before accepting. Verify that B now sees A’s household and that B’s previous note never appears on A. Check that the owner uses the private database and the participant uses the shared database, with one active engine each.
2. With B offline, tick a packing item. Rename the same item on A. Reconnect B and sync both ways. Check that the renamed item is ticked on both devices. Rename it on both while one is offline. Verify that the newer name stays, the device that merged shows a notice, and both partners can find the conflict and restore the other name in History.
3. On A, draft a question about a task. Confirm that B sees it only after A sends it. Have B add a comment to the same discussion and check that A sees it alongside the question and answer. Delete a different item on A while B is offline. Reconnect B and confirm it stays deleted. Relaunch both apps and check that the console shows few or no records fetched.
4. Repeat invitation acceptance with B’s app terminated. Interrupt the initial import, relaunch and retry. Confirm B’s prior household is never uploaded. Revoke B’s access on A and verify B’s next sync reports an error without redirecting data to another zone. On B, leave and keep a copy. Verify B owns a separate household, A’s household is unchanged and B can invite someone. Repeat with **Remove it from this iPhone** and confirm the household disappears from B.
5. Invite a third account on A and accept on an old iPhone with **Use as the home’s display**. Check that A and B show it as connected, that it still opens as the display after a relaunch, and that ticking a routine there gives the person chosen the credit in History on all three. Turn its network off for 20 minutes and check that it says how old its information is. Remove the display on B, and check that the old phone leaves the household while A and B keep theirs.
6. Upgrade a test installation containing legacy personal records and a household record with the same UUID. Confirm the household version stays visible and syncs, while the old personal records on disk and in iCloud remain unchanged. On a fresh installation, confirm no `Personal` zone is created.
