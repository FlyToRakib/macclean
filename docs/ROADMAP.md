# MacClean roadmap

Goal: grow MacClean from a safe cache cleaner into a full storage app (disk map, app
uninstaller, large/duplicate files, Apple data guides, login items, menu bar), **without
weakening the safety model in the README**.

Each phase ships on its own: core logic in `MacCleanCore` with tests on the fake home folder,
then the UI, then a README update.

## Safety rules for every phase

These come on top of the existing rules (allowlist, path guard, in-use check, Trash first,
no admin, deletion log).

1. **Two deletion paths, never mixed.**
   - *Automatic*: `Cleaner` + `Allowlist`, exactly as today. It's the only path that can
     pre-select things.
   - *User-picked*: a new `TrashAction` for things the person picks one by one (apps, large
     files, duplicates, leftovers). Trash only, nothing pre-selected unless the match is exact,
     and a confirmation sheet listing every path and size.
2. **Finding is read-only.** Scans, maps and inventories never change anything.
3. **No admin rights, ever.** If macOS needs a password to remove something, MacClean skips it
   and says why (for example "use the app's own uninstaller").
4. **Never touch** `/System`, `/usr`, `/bin`, `/sbin`, `/private`, `/Library` (system-wide),
   Apple-signed apps, MacClean itself, or anything outside the allowed roots (see Phase 0).
5. **Checked again right before acting**, not just at scan time: path guard, still exists, same
   inode and size as scanned, not running.
6. **Everything is logged** in History and can be put back while it's still in the Trash.
7. **Honest numbers.** Totals say "about" when APFS clones or unreadable folders make the exact
   figure unknowable. "Space freed" counts only after the Trash is emptied.

---

## Phase 0: Foundation (done; the scan engine shipped in Phase 1)

Prepares the code for many features. No visible change apart from navigation.

- Commit or set aside the current uncommitted edits.
- **Navigation:** replace the two-tab picker in `ContentView` with a `NavigationSplitView`
  sidebar: Overview, Clean Up, Storage Map, Applications, Large & Old Files, Duplicates,
  Apple Data, Login Items, History. Empty sections stay hidden until their phase ships.
- **`PathGuard` scopes:** today it only allows paths inside home. Add explicit, fixed *allowed
  roots* (home, `/Applications`, `~/Applications`) chosen by each caller, so the uninstaller can
  reach `/Applications` while the cache cleaner stays home-only. The roots are injectable, so
  tests can use a fake `/Applications`.
- **`TrashAction`** (core): takes user-picked `Target { path, expectedInode, expectedSize,
  reason }`. It re-runs the guard and checks inode and size, then trashes the target and
  returns a `CleanRun`.
- **History format:** add an optional `source` (`allowlist`, `app`, `largeFile`, `duplicate`,
  `leftover`, `loginItem`) to `CleanRun.Item`, decoding old files without it. `restore()`
  already works for any trashed entry.
- **Scanning infrastructure** (moved to Phase 1, where its first user is): a shared, cancellable scan engine with progress and a cache of
  the last results (`~/Library/Caches/com.flytorakib.macclean/`, which is already excluded
  from cleaning). Later phases reuse it instead of walking the disk again.

Tests: guard scopes (allowed and refused roots), `TrashAction` refuses changed or replaced
files, old history files still decode.

## Phase 1: Storage map (read-only) (done)

Shipped: free space including purgeable space, a parallel cancellable scanner, categories, a treemap with drill-down, a list with Reveal in Finder, a cached last map and `macclean-report --storage`. The Spotlight fast path moves to Phase 3, where large-file search needs it.


- **Free space that matches System Settings:** extend `DiskSpace` with
  `volumeAvailableCapacityForImportantUsageKey` (includes purgeable space) next to the
  current `statfs` value. Show "Available" plus "of which macOS can free by itself: X".
- **Tree builder** (`StorageTree`): one `fts` walk of the home folder (and `/Applications`)
  using the existing `FileWalk`, building nodes with allocated sizes. Hard links are counted
  once (already done). Memory is capped by keeping the top N children per folder and folding
  the rest into "Other". Cancellable, with progress.
- **Fast path for big files:** a Spotlight `NSMetadataQuery` on `kMDItemFSSize` gives instant
  results while the full walk runs. Spotlight skips some folders, so the walk stays the source
  of truth.
- **Categories:** Apps, Documents, Developer, Photos, Messages, Mail, Music & TV, iCloud,
  Caches, Trash, Other. Each is just a fixed set of path rules over the tree.
- **UI:** a sunburst or treemap drawn with SwiftUI `Canvas`, a breadcrumb for drilling down, a
  sortable list beside it, and Reveal in Finder. A button opens System Settings → Storage
  (`x-apple.systempreferences:com.apple.settings.Storage`) for System Data, which has no public
  API.
- **Full Disk Access:** unreadable folders are marked "or more", reusing the existing
  `complete` flag.

Tests: tree sizes on a fixture, top-N folding, category rules, cancellation.

## Phase 2: Applications and uninstaller (done)

Shipped as planned, plus a separate refusal for macOS's App Management protection (apps you own that macOS won't let another app change). Unloading a user LaunchAgent before trashing it moves to Phase 5 with the rest of the launchctl handling; for now the agent's plist goes to the Trash and the job stops at the next login.


**Inventory** (`AppInventory`, read-only):
- The `.app` bundles in `/Applications`, `~/Applications` and their subfolders (for example
  `Utilities`).
- For each app:
  - **Details:** name, bundle ID, version and size.
  - **Mac App Store or not:** an App Store app has a `Contents/_MASReceipt` folder.
  - **Who signed it:** the Team ID, and whether Apple signed it (`SecStaticCode`).
  - **Last used:** Spotlight's `kMDItemLastUsedDate`.
- **Footprint per app:**
  - *Exact matches by bundle ID*, which are safe to pre-select: `~/Library/Containers/<id>`,
    `Caches/<id>`, `Preferences/<id>.plist`, `Saved Application State/<id>.savedState`,
    `HTTPStorages/<id>`, `WebKit/<id>`, `Application Support/<id>`, `LaunchAgents/<id>*.plist`.
  - *Matches by name*, which are left unchecked: `Application Support/<Name>`,
    `Logs/<Name>`.
  - *Group Containers* (`<TeamID>.*`): included only when no other installed app from the same
    team remains, and even then left unchecked.

**Uninstall rules:**
- Trash only, through `TrashAction` with the `/Applications` scope.
- Refused, with the reason shown:
  - the app is running;
  - Apple signed it, or it's in `/System`;
  - it's MacClean itself;
  - the bundle is root-owned or not writable (that would need an admin password);
  - it has a privileged helper, a system extension or a LaunchDaemon (found under
    `/Library/PrivilegedHelperTools` or `/Library/LaunchDaemons`). Message: "Use <app>'s own
    uninstaller".
- If the app has a user LaunchAgent, unload it first (`launchctl bootout gui/<uid>`), then
  move it to the Trash.
- Logged as one History run, and Put Back restores the app and its data together.

**Leftovers from uninstalled apps:** folders in Containers, Caches, Preferences and
Application Support whose bundle ID matches no installed app. Anything `com.apple.*` is
skipped. They're review-first: Trash is allowed, but nothing is pre-selected.

Note: reading other apps' Containers triggers macOS 14's "access data from other apps" prompt
unless Full Disk Access is on. Onboarding explains this (Phase 6).

Tests: inventory and footprint matching on a fake home and a fake `/Applications`, every
refusal rule, Group Container sharing, restore of an app.

## Phase 3: Large and old files, unused apps, duplicates (done)

Shipped: one read-only walk of home feeding Large Files (size, kind, "not used in 90 days") and Duplicates (size → both ends → full SHA-256, APFS private-size savings, keep-one rule re-checked before moving), plus an unused-app filter. Protected folders are now split: personal folders (Documents, Desktop, Downloads...) allow files you tick one by one, locked folders (iCloud Drive, cloud storage, Keychains, `.ssh`, your own) never. Not done: the Spotlight fast path (the walk skips `~/Library`, so it is quick) and `Install macOS*.app`, which lives in `/Applications` and is handled by the Applications screen.


**Large and old files:**
- Builds on the existing walk in `Scanner.scanReview`.
- Filters for size, last opened (Spotlight), kind (video, disk image, archive, installer) and
  folder.
- Includes Downloads and old `.dmg`/`.pkg` installers, plus `Install macOS*.app` (about 13 GB).
- Action: Trash the files you tick, with a confirmation.

**Unused apps:** Phase 2's inventory, sorted by "not opened in 90+ days" and size.

**Duplicates** (`DuplicateFinder`):
1. Group files by size; files under 1 MB are skipped by default.
2. Hash the first and last 64 KB of each candidate.
3. Compute a full SHA-256 (`CryptoKit`, streamed), so no file is fully loaded into memory.
4. Skip the inside of bundles and packages: `.app`, `.photoslibrary`, `.git`, `node_modules`,
   `.xcodeproj`, `Library`.
5. Detect APFS clones with `getattrlist` (`ATTR_CMNEXT_CLONEID`, `ATTR_CMNEXT_PRIVATESIZE`), so
   clones are never shown as savings, since deleting one frees nothing.
6. **Keep-one rule:** you can never tick every copy in a group. The default pick to keep is the
   oldest copy, or the copy in a folder you choose.

Tests: hashing stages, clone handling, keep-one rule, files changed between scan and delete.

## Phase 4: Apple data guides (no deleting) (done)

Shipped as planned, plus wallpaper and screen saver videos (`com.apple.idleassetsd`). `xcrun simctl delete unavailable` is listed as a Terminal step rather than a button, so this phase deletes nothing; it needs Xcode, which this build machine doesn't have. Time Machine snapshots are counted with the purgeable space macOS reports. Still to check by hand: the Wallpaper settings link (`com.apple.Wallpaper-Settings.extension`). The app buttons open apps by bundle ID and are hidden when the app isn't installed.


Cards with a size and a button that opens the right Apple screen or app:

| Data | Where it lives | The Apple way to reduce it |
| --- | --- | --- |
| Photos | `~/Pictures/*.photoslibrary` | Photos → Settings → iCloud → Optimize Mac Storage |
| Messages | `~/Library/Messages` (needs Full Disk Access) | Messages → Settings → Keep messages: 30 days, or remove attachments in System Settings → Storage |
| Mail | `~/Library/Mail`, Mail Downloads | Remove attachments in Mail; Mail Downloads is regenerated |
| Music, TV, Podcasts | `~/Music`, the TV library | Remove downloads inside each app |
| iCloud Drive | `~/Library/Mobile Documents` | System Settings → Apple Account → iCloud → Optimize Mac Storage |
| iPhone and iPad backups | `MobileSync/Backup` (already shown) | Finder → device → Manage Backups |
| Xcode simulators and runtimes | `CoreSimulator/Devices`, runtimes | Offer `xcrun simctl delete unavailable`, a user-level command, with confirmation |
| GarageBand and Logic sounds | `/Library/Application Support/...` | In the app: Sound Library → Remove (needs admin, so a guide only) |
| Time Machine local snapshots | Count from `tmutil` (already shown) | Explain that macOS frees them on its own |

Tests: detection and sizes on fixtures. The deep links are checked by hand.

## Phase 5: Login items and background apps (done)

Shipped as planned. Loaded state comes from `launchctl list` (your session only), which also gives the last exit status, so agents that fail to start are flagged, as are agents whose program no longer exists. Turning off checks the plist is a regular file directly in `~/Library/LaunchAgents` and unchanged, and leaves it in place if `bootout` fails. Vendor-wide agents (Google, Adobe updaters) aren't tied to an app unless their label or program matches it. The "Open MacClean at login" switch hasn't been tried by hand yet.


Honest limit: macOS has no public API to list or turn off *other* apps' login items, and only
root can dump that list. So:

- **View:**
  - plists in `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons`
    (all readable), mapped to their apps through Phase 2's inventory;
  - whether each one is loaded (`launchctl print gui/<uid>`).
- **Turn off:**
  - *Your own LaunchAgents* (`~/Library/LaunchAgents`): unload with `launchctl bootout`, then
    move to the Trash, with a confirmation and a History entry.
  - *System-wide items*: a button to System Settings → General → Login Items & Extensions.
    MacClean never does this itself.
- **MacClean's own login item** (for the menu bar in Phase 6): `SMAppService.mainApp`, off by
  default.

Tests: plist parsing and mapping, the bootout command, refusing anything outside
`~/Library/LaunchAgents`.

## Phase 6: Menu bar, alerts, onboarding, polish (done)

Shipped: the menu bar item, the low-space alert (alerts once, re-arms 2 GB above the threshold), the optional automatic clean (limited to `AutoClean.itemIDs`, Trash only, only while MacClean runs), a three-page welcome, VoiceOver labels on icon-only buttons, a String Catalog (`Resources/Localizable.xcstrings`, kept by `scripts/strings.py` without Xcode and compiled into the app by `build-app.sh`), and a light-mode pass over every screen (warning text now uses a darker orange in light mode). Checked by hand: the menu bar item and panel, the welcome, Settings, every screen in light mode, and a test German translation showing in the app. Not tried by hand: the notifications themselves (they need macOS's notification permission). Known limit for translators: plurals are still built in code ("file%@"), and some text comes from MacCleanCore as plain strings, so not every word is in the catalog yet.


- **Menu bar:** a `MenuBarExtra` showing free space, a "Scan" button and a link to the main
  window.
- **Low-disk alert:** a `UserNotifications` alert when free space drops below a threshold you
  set. It only checks free space, cheaply, every few minutes, and never scans in the background.
- **Optional scheduled clean:** off by default. Allowlist items only, Trash method, skips
  anything in use, and sends a notification with the result.
- **Onboarding:**
  - what MacClean does and never does;
  - Full Disk Access, step by step, plus the "data from other apps" prompt;
  - where Trash, History and Put Back are.
- **Polish:**
  - VoiceOver labels and keyboard navigation;
  - Dynamic Type where macOS supports it;
  - light and dark mode checks;
  - an empty state and an error state for every screen;
  - text kept ready for translation (String Catalog).

## Phase 7: Distribution (ready, waiting for a Developer ID)

- **Release script:** `scripts/release.sh` runs the tests, builds a universal app, notarizes
  and staples it, makes a DMG with an Applications link, signs, notarizes and staples the DMG,
  and writes a SHA-256. Tried ad-hoc: universal (the Intel half runs under Rosetta), the DMG
  mounts with the app and the link, and the checksum matches. The notarization steps run only
  with a Developer ID, so they haven't run yet.
- **Developer ID and notarization:** waiting for a paid Apple Developer account. Then it's one
  command (see README, "Distributing to other people").
- **No auto-updates.** Decided: MacClean stays fully offline, so no Sparkle. New versions come
  from GitHub Releases.
- **Privacy:** no analytics, no crash upload, no network. The privacy policy is the README's
  safety section.
- **Release checklist:** in the README. A manual pass on macOS 14 is still to do (needs a
  macOS 14 Mac or virtual machine).
- **DMG background:** left out. A custom background needs Finder scripting to lay out, which
  this build setup avoids; the DMG shows the app next to the Applications link.

---

## Rough size and order

| Phase | Size | Depends on |
| --- | --- | --- |
| 0 Foundation | Medium | n/a |
| 1 Storage map | Medium–Large | 0 |
| 2 Uninstaller | Large | 0 (uses 1's scan engine) |
| 3 Files and duplicates | Medium–Large | 0, 2 (unused apps) |
| 4 Apple data guides | Small | 1 |
| 5 Login items | Medium | 2 |
| 6 Menu bar and polish | Medium | any |
| 7 Distribution | Small (plus Apple account) | any |

## Decisions

1. **Protected folders and files you pick:** decided, yes for files you tick in Large Files and
   Duplicates; never for iCloud, CloudStorage, Keychains, `.ssh` or folders you lock.
2. **Network for updates:** decided, no updater; MacClean stays offline.
3. **Scheduled cleaning:** decided, included in Phase 6, off by default.
4. **Developer ID:** not yet; the release script is ready for it.
5. **Minimum macOS:** keep macOS 14?
