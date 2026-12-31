# Keyline Keyboard (retired)

Development moved to [Keyline](https://github.com/dpinney/keyline). The iPhone app now includes the keyboard, clipboard history and snippet library. Keyline for Mac uses the same library format.

If you used the standalone keyboard, install Keyline on the same iPhone and check your snippets and pins in **Clipboard History → Keyboard** before removing the old app. Enable **Keyline** under **Settings → General → Keyboard → Keyboards**. Full Access can stay off.

## Historical documentation

Search your local snippets, links, file links and short-lived clips from an iPhone keyboard. Tap a result to insert its value at the cursor. Search keystrokes stay in Keyline. A file entry inserts a plain HTTPS address. Keyline never opens the file, uploads a document or changes sharing permissions.

## First insertion

1. Install the app on iOS 16 or later. In Settings → General → Keyboard → Keyboards, tap Add New Keyboard and choose Keyline Keyboard. Leave Full Access off.
2. Open **Set up** in Keyline. Tap the practice field and hold the globe to switch to Keyline Keyboard.
3. Type `qr`. The practice field should stay unchanged. Tap **Quick reply** to insert the sample. If you already have a library, try one of your aliases instead.
4. Switch back with the globe. In **Library**, tap + to add a snippet, link or file. Choose a short alias. To reuse a Drive document, copy its sharing link in Drive, save it as a File, then search the alias in an unsent draft in Mail, Messages or Slack. Check the recipient’s access in Drive.

## Search and manage

- Tap **123** for digits and punctuation, **ABC** for letters. Search supports up to 64 characters. Space separates terms. The filter icon narrows results to one kind. The × button clears both the query and the filter. Backspace erases only the query. Hold it to repeat.
- Scroll through all matches. The keyboard shows recent clips and pinned items first when the query is empty. With a query, it ranks exact aliases, exact titles, alias prefixes, title prefixes, initials and matching terms in that order. Pins break ties within a rank. Matching ignores case, accents and character width. A short Latin alias helps with titles that require another alphabet.
- Searches cover titles, aliases, kinds, snippet and clip text, and the host and decoded path of link and file URLs. URL query parameters and fragments stay out of the link index. Insertion preserves the complete original value, including URL parameters, spacing and line breaks. A host can apply its own formatting.
- Tap or hold the arrows to ask the host to move its cursor. **Date** inserts the local Gregorian date as `YYYY-MM-DD`. The globe may appear on the system bar below the keyboard. Keyline has no host delete key.
- In **Library**, tap an item to edit or toggle its pin. Swipe right to pin and left to delete. Six synthetic samples appear until you add or import items. Tap a sample to use it as a template. Removing the last item restores the samples. **Library → … → Erase library** removes all permanent entries after confirmation. It leaves saved clips alone.

## JSON import

Choose **Library → … → Import JSON from Files**. Review the count before replacing all local entries and pins. The original file stays unchanged. Edits in Files or iCloud Drive do not refresh this copy. Existing on-device libraries retain their entries and clips. Items saved before pins were added start unpinned.

For plain snippets, save a dictionary as JSON.

```json
{"qr":"Thanks for checking.","sig":"Best wishes"}
```

For a mixed library, supply an array.

```json
[
  {"title":"Quick reply","alias":"qr","kind":"snippet","value":"Thanks for checking.","pinned":true},
  {"title":"Guide","alias":"gd","url":"https://example.invalid/guide"},
  {"title":"Manual.pdf","alias":"mp","kind":"file","value":"https://example.invalid/manual.pdf"}
]
```

The importer also accepts `name` for title, `shortcut` for alias and `text` for snippet value. Invalid rows reject the batch. Links and files require HTTPS without embedded credentials. Limits are 5,000 entries, 4,000,000 bytes for both input and normalized entries, 256 UTF-8 bytes per title, 64 per alias and 2,048 per value.

## Clips and privacy

- In **Clips**, tap Paste or type text, review it and tap **Save for 10 minutes**. Delete one saved clip with its trash button or clear the list. The app clears unsaved clip and practice text when it enters the background. It never monitors the clipboard.
- In an editable field, select text and tap **Clip +** on the keyboard. This reads only the selected text when the host provides it. Session clips stay in keyboard memory for up to 10 minutes of use. Tap a row’s trash button to delete it. In portrait, tap the header trash button twice to clear the session. iOS may end the keyboard process earlier.
- Each list holds 20 clips of up to 2,048 UTF-8 bytes each. Saving the same value again in a list moves it to the front and restarts its timer. The keyboard rechecks expiry at insertion. The app removes expired disk records when active or next opened. Suspension prevents a guarantee of immediate physical deletion. Deleting a clip does not erase the clipboard or previously inserted text.
- Only the app writes the App Group file. Writes are atomic, use complete file protection and exclude the directory from backup. The extension requests no Full Access. There is no network client, analytics or query history. Avoid passwords, private links and secrets. Anyone using the keyboard can see its results.
- [Apple documents read-only access to the containing app’s shared containers](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard) with Full Access off. If a read fails, **Samples only** indicates that the keyboard is using bundled samples and session clips. Unlock the phone, open Keyline and switch keyboards again. Password and certain phone fields use the system keyboard. A host may block custom keyboards or restrict selection and cursor movement.

## Build and test

Use the shared `KeylineKeyboard` scheme in `KeylineKeyboard.xcodeproj`. Signing requires both the app (`org.pinney.KeylineKeyboard`) and extension (`org.pinney.KeylineKeyboard.Keyboard`) to have access to `group.org.pinney.KeylineKeyboard`. For a fork, update both bundle IDs and the group in the entitlements, `Shared/Catalog.swift` and the tests.

```sh
bash Scripts/test.sh
sh demo.sh
xcodebuild archive -project KeylineKeyboard.xcodeproj -scheme KeylineKeyboard \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$PWD/build/KeylineKeyboard.xcarchive" \
  CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION=23
```

The extension reads and indexes on a serial background queue. A burst of field switches keeps only the newest pending request. Each tap rechecks the catalog off the main thread, then checks the live document, result identity and expiry before insertion. If a field, selection or result changes while the read is in progress, tap the intended result again.

Offline checks cover search, exact insertion, migration, edits, pins, batch rejection, expiration, selection isolation, bounded reloads, stale completions, storage failure and keyboard layout geometry. The terminal host uses synthetic data and a movable caret. The benchmarks report 5,000-row search times on the build machine, including an uncapped search over a 3.29 MB library. They exclude rendering and host response time. A generic unsigned archive checks compilation and packaging.

### Signed-device acceptance

Use synthetic content and unsent drafts.

1. On a fresh install, complete the practice steps. Put the caret between A and B. Type `qr`, confirm the draft remains `AB`, then insert the exact reply between the letters. Test hold-to-repeat on both arrows and backspace. Backspace must stop at an empty query without deleting host text.
2. With Full Access off, import the mixed example and save a unique clip. Switch back to Keyline. Search `mp`, `manual.pdf` and the clip text. Verify verbatim insertion. If only samples appear, inspect the signed App Group entitlements on both targets. Shared reading on a signed phone is a release gate.
3. Add, edit, pin, unpin and delete an item. Switch out and back after each change. Verify the keyboard never inserts a removed or replaced value. Try invalid JSON and confirm your existing items remain intact.
4. Delete a saved clip. Save another, leave the app closed for 10 minutes and confirm it cannot insert. Reopen Keyline and check the saved list. Save selected text with Clip +, then clear the session and verify the app’s saved list is unchanged.
5. Test portrait and landscape, light and dark appearance, VoiceOver, globe switching, the kind filter, Date, long URLs, multiline snippets, emoji and a secure field. Check Mail, Safari, Slack, Messages and an editable Drive or Docs field. Record host restrictions separately.
