# Keyline Keyboard

Search local snippets, links, file URLs and saved text from an iPhone keyboard. Tap a result to insert its value at the cursor. Query keystrokes stay in the keyboard. Links insert plain text. The keyboard never opens a file, changes sharing permissions or uploads a document.

## Start

1. Install the signed app on iOS 16 or later. In Settings → General → Keyboard → Keyboards, tap Add New Keyboard and choose Keyline Keyboard.
2. Open the app’s test field and hold the globe key to switch keyboards. Type `qr`, then tap Quick reply. Six synthetic examples are available until you import your own library.
3. Tap Date for a local Gregorian date in `YYYY-MM-DD` format. Arrows ask the host to move the cursor. Backspace edits only the search. There is no forward delete.

Search ranks exact aliases, exact titles, title prefixes, initials and matching terms. It ignores case and accents. Only snippets and clips are searched by body. File and link searches use titles, aliases and kind. A host may restrict third-party keyboards or selection access. Password and certain phone fields use the system keyboard.

## Import a library

Choose **Import JSON from Files** in the app. Review the count and confirm to replace the local library. The source file stays untouched. Editing a file in iCloud Drive does not update this local copy automatically. Use **Remove imports** to return to samples.

For plain snippets, save an object like this as a JSON file.

```json
{"qr":"Thanks for checking.","sig":"Best wishes"}
```

For a mixed library, save an array.

```json
[
  {"title":"Quick reply","alias":"qr","kind":"snippet","value":"Thanks for checking."},
  {"title":"Guide","alias":"gd","url":"https://example.invalid/guide"},
  {"title":"Manual.pdf","alias":"mp","kind":"file","value":"https://example.invalid/manual.pdf"}
]
```

The importer also accepts `name` for title, `shortcut` for alias and `text` for snippet value. It rejects invalid rows as a batch. Links and files require HTTPS. Limits are 5,000 entries, 4 MB for both input and normalized entries, 256 UTF-8 bytes per title, 64 per alias and 2,048 per value.

## Clips and privacy

- In the app, use Paste, review the text and tap **Save clip for 10 minutes**. Delete one saved clip with the trash button or use **Clear saved clips**. There is no background clipboard collection.
- In the keyboard, select text in the host and tap **Save selection**. These clips stay in keyboard memory. Use **Delete** or **Clear session** in the keyboard. iOS may end the process earlier.
- Each list holds at most 20 clips. The keyboard checks expiry again on insertion. The app purges expired records from disk when active or next opened. Expiration cannot guarantee immediate physical deletion while suspended. Deleting a clip cannot erase the original clipboard or previously inserted text.
- Only the containing app writes the protected local App Group file. It excludes the directory from backup. The keyboard requests no Full Access and has no network client, analytics or telemetry. If shared data is unavailable it falls back to samples and session clips. Treat imported values as visible whenever the keyboard is open. Keep passwords and sensitive URLs out of this library.

## Build and test

Use the shared `KeylineKeyboard` scheme in `KeylineKeyboard.xcodeproj`. Signing requires both the app (`org.pinney.KeylineKeyboard`) and its extension (`org.pinney.KeylineKeyboard.Keyboard`) to have access to `group.org.pinney.KeylineKeyboard`. For a fork, change both bundle IDs and the group in the entitlements and in `Shared/Catalog.swift`.

```sh
./Scripts/test.sh
sh demo.sh
xcodebuild archive -project KeylineKeyboard.xcodeproj -scheme KeylineKeyboard \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$PWD/build/KeylineKeyboard.xcarchive" \
  CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION=23
```

The Swift tests cover ranking, Unicode, insertion into a mock draft, import validation, local persistence, deletion, clip expiry and replacement. The search benchmark runs on the build machine. An unsigned archive checks compilation and packaging. It cannot establish keyboard access on a signed phone.

### Signed-device acceptance

1. With Full Access off, place the caret between A and B in an unsent draft. Type `qr` in Keyline. The draft must remain `AB` until tapping Quick reply. Confirm the inserted text sits between A and B and that the globe can switch back.
2. Import the mixed example above and save a unique test clip in the app. Switch back into the keyboard. Search `mp` and the unique text. Confirm both insert verbatim. If only the samples appear, inspect the signed App Group entitlements on both targets. Shared access with Full Access off is a release gate.
3. Delete a saved clip and remove imports. Reopen the keyboard and check neither remains searchable. Save another clip. Leave the app closed for 10 minutes and confirm the keyboard no longer inserts it. Reopen the app and check the list is empty.
4. Save selected text from the keyboard and clear that session. Confirm the saved app list is unaffected. Check arrows, date, a secure field and globe switching in Mail, Messages, Safari and a document editor. Record any host-specific restrictions. Never send the test drafts.
