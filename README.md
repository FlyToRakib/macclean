# MacClean

Storage optimization: save disk space on your Mac, safely.

A small native macOS app (SwiftUI, macOS 14+) that shows what is filling your disk and cleans
**only caches that rebuild themselves**. Everything else it finds is listed for you to review in
Finder; it never deletes those.

It is a port of the `mac-clean` shell script, with the same allowlist, path guard, protected
folders and running-app checks, plus a Trash-first cleanup you can undo.

## Install

1. Download `MacClean-<version>.dmg` from
   [Releases](https://github.com/FlyToRakib/macclean/releases/latest).
2. Open the DMG and drag **MacClean** onto **Applications**.
3. Open MacClean from Applications. This build isn't notarized by Apple yet, so macOS stops it
   the first time:
   - **macOS 15 or later:** click **Done** in the warning, open **System Settings → Privacy &
     Security**, scroll down to "MacClean was blocked…", click **Open Anyway**, and confirm.
   - **macOS 14:** right-click MacClean in Applications, choose **Open**, then **Open** again.

   You only do this once. Later versions will be notarized and open normally.
4. Optional: give it **Full Disk Access** (the welcome screen shows how) so it can measure
   everything.

To check the download, compare `shasum -a 256 MacClean-<version>.dmg` with the `.sha256` file
on the release page. Needs macOS 14 or later, on Apple silicon or Intel.

## Build and test

Xcode is not required. The Command Line Tools are enough (SwiftPM and swift-testing).

```bash
scripts/test.sh               # 121 tests: path guard, allowlist, cleaner, trash action, storage map, apps, large files, duplicates, Apple data, login items, alerts, history
scripts/build-app.sh          # builds build/MacClean.app, ad-hoc signed, Hardened Runtime
open build/MacClean.app
.build/debug/macclean-report  # read-only text report, same layout as `mac-clean`
.build/debug/macclean-report --storage  # read-only storage map summary (categories, biggest folders)
.build/debug/macclean-report --apps     # read-only: apps, their data, why any can't be removed, leftovers
.build/debug/macclean-report --files    # read-only: large files and duplicate groups in your home folder
.build/debug/macclean-report --apple    # read-only: Apple's own data (Photos, Messages, backups...) and its size
.build/debug/macclean-report --login    # read-only: launch agents and daemons, and which are running or broken
swift scripts/make-icon.swift # regenerates Resources/AppIcon.icns
```

`UNIVERSAL=1 scripts/build-app.sh` builds for both Apple silicon and Intel.

With only the Command Line Tools for macOS 27, `@State` and `@Test` can fail with "plugin for
module 'SwiftUIMacros' (or 'TestingMacros') not found": the tools ship no SwiftUI macro plugin.
`scripts/test.sh` and `scripts/build-app.sh` work around it (see `scripts/toolchain.sh`): they
build against the newest older SDK and load the testing plugin by path.

Layout:

| Path | What |
| --- | --- |
| `Sources/MacCleanCore` | All file-system logic and safety rules. No UI, no network. |
| `Sources/MacClean` | The SwiftUI app. |
| `Sources/macclean-report` | Read-only CLI report for comparing scans with the script. |
| `Tests/MacCleanCoreTests` | Tests. They create a fake home folder in the system temp folder and only delete inside it. |

## Storage Map

A read-only map of what fills the disk (sidebar → Storage Map, or ⇧⌘R):

- **Free space like System Settings shows it:** free now, plus what macOS can free by itself
  (purgeable space: caches it manages, iCloud copies, local snapshots).
- **Categories:** Applications, Developer, Caches, Downloads, Documents & Desktop, Photos &
  Videos, Music & TV, iCloud Drive and cloud folders, Mail & Messages, Trash, other files in
  your home folder, and "macOS and system data" (used space outside what MacClean can scan,
  plus folders it couldn't read). "Open Storage Settings…" goes to Apple's own breakdown.
- **Treemap and list** of your home folder and `/Applications`; click a folder to open it, and
  Reveal in Finder from any row. Apps and libraries (Photos, Music) count as one item, like in
  Finder.
- One walk of the disk with `fts`: no symlinks followed and no other volumes; hard links counted
  once. On a Mac with about 800,000 files it takes about 20 seconds and can be cancelled. Sizes
  marked "+" include folders macOS wouldn't let MacClean read (Full Disk Access).
- The last map is kept in `~/Library/Caches/com.flytorakib.macclean/storage-map.json` so the
  screen isn't empty at launch. Deleting that file is harmless.

Nothing on this screen moves or deletes anything.

## Applications

Sidebar → Applications lists the apps in `/Applications` and `~/Applications` with their size,
version and when they were last opened (from Spotlight), sortable by size, name or last opened.

**Removing an app** moves it and the data you tick to the Trash, after a confirmation; History
can put it all back. Its data is found in `~/Library` by the app's bundle ID (Container,
Application Support, Caches, Preferences, saved state, web data, logs, launch agents; ticked) and
by its name or developer team (unticked, because such folders can be shared). MacClean refuses,
and says why, when an app:

- is made by Apple or lives in `/System`, or is MacClean itself;
- is open;
- comes with its own uninstaller in its folder (Adobe, Maxon...);
- installed system helpers (a privileged helper, system extension, or a launch daemon/agent in
  `/Library` tied to it): those need an administrator, so use the app's own uninstaller;
- is installed for all users (root-owned, often from the App Store), which needs an administrator;
- is protected by macOS's App Management setting (drag it to the Trash in Finder, or allow
  MacClean under Privacy & Security → App Management).

**Leftovers** are folders named after bundle IDs of apps that aren't installed (Containers,
saved state, scripts, web data, preferences). MacClean skips Apple's, anything macOS knows an app
for, helpers of installed apps, and anything from the same developer as an installed app (they
share updaters). They are guesses, so nothing is ticked.

## Menu bar, alerts and automatic clean

- **Menu bar:** free space (as Finder counts it), a cache scan, and a way into the window. It
  never cleans. With it on, closing the window keeps MacClean running there. Turn it off in
  Settings → Startup and menu bar.
- **Low-space alert** (off by default): checks free space every 5 minutes, never scans, and
  sends one notification when space drops below 5–50 GB. It stays quiet until space recovers
  2 GB past the threshold.
- **Automatic clean** (off by default): weekly or monthly, only while MacClean is open. It
  cleans a short list of caches that rebuild cheaply (old logs, npm, Yarn and Cargo download
  caches, Xcode DerivedData, Simulator caches), always to the Trash, skips anything in use,
  logs it in History and sends a notification. App caches and big downloads (Claude VM images,
  Gradle, Maven, pnpm, Adobe) are never cleaned automatically.
- **Welcome:** shown on first launch, and from Help → Welcome to MacClean.

## Translations

The app's text lives in a String Catalog, `Resources/Localizable.xcstrings`. After changing
text in the app, update it with `scripts/strings.py extract` (no Xcode needed). Add a language
in Xcode's catalog editor or by editing the JSON; `scripts/build-app.sh` builds every
translated language into the app.

## Login items

Sidebar → Login Items lists the launch agents and daemons in `~/Library/LaunchAgents`,
`/Library/LaunchAgents` and `/Library/LaunchDaemons`, with the app each belongs to (when MacClean
can tell), whether it starts at login, keeps running or runs on a schedule, whether it is running
now, and whether it fails to start or points at a program that no longer exists.

- **Yours** (`~/Library/LaunchAgents`): tick and turn off. MacClean stops the job
  (`launchctl bootout gui/<uid>`), then moves its plist to the Trash, logged in History. Put Back
  restores the plist and the job starts again at your next login. A job macOS won't stop is left
  alone. Only regular `.plist` files directly in that folder, unchanged since the scan, qualify.
- **For all users** (`/Library`): shown with a lock. Changing them needs an administrator, so
  MacClean only offers a button to System Settings → General → Login Items & Extensions.
- Apps added under "Open at Login" and newer background items (`SMAppService`) aren't listed:
  macOS has no public API for other apps to read them.

Settings → Startup → "Open MacClean at login" (`SMAppService.mainApp`) is off by default.

## Apple data

Sidebar → Apple Data measures data that belongs to Apple's apps and features: Photos libraries,
Messages, Mail, Music/TV/Podcasts downloads, iCloud Drive files kept on this Mac, iPhone and iPad
backups, Xcode simulators, GarageBand and Logic sounds, wallpaper and screen saver videos, and
Time Machine local snapshots. Deleting these by hand can break the apps, so MacClean never touches
them. Each card shows the size, the steps to reduce it the Apple way, and a button that opens the
right app or System Settings pane (apps that aren't installed get no button). Messages, Mail and
device backups need Full Disk Access to measure.

## Large files and duplicates

Sidebar → Large Files and Duplicates share one read-only walk of your home folder that collects
files of 1 MB or more. It skips `~/Library` (app data), the Trash, hidden folders, project
dependencies (`node_modules`, `Pods`, `site-packages`), the inside of apps and other packages, and
locked folders. Virtual machines (`.utm`, `.pvm`, `.vmwarevm`), `.sparsebundle` and `.xcarchive`
are listed as one item.

**Large Files** lists files of 50 MB to 1 GB or more, with their kind (video, disk image,
installer, archive...), filters by kind and "not used in 90 days" (the later of when Spotlight
saw it opened and when it was modified). Nothing is ticked.

**Duplicates** are matched by contents, not by name: same size, then the same first and last
64 KB, then the same full SHA-256, read 1 MB at a time. Hard links are left out (removing one
frees nothing). Savings use APFS's private size per file, so a clone, which shares its space with
the original, isn't counted as space you'd get back. You can never tick every copy of a file, and
right before anything moves MacClean checks that a copy that stays is still the file it scanned.
"Select Extra Copies" ticks every copy but the one marked Keep: outside Downloads, then the oldest.

Both move the files you tick to the Trash, after a confirmation, and History can put them back.

Applications also has a "Not opened in 90 days" filter for apps you no longer use.

## Safety model

1. **Fixed allowlist only.** `Allowlist.items` in `MacCleanCore/Allowlist.swift` is the complete
   list of things the app can clean. Paths are hard-coded relative to your home folder; there is
   no way to type a path in v1. The cleaner also refuses any item that isn't literally on this list.

   | Item | Path | How |
   | --- | --- | --- |
   | App caches | `~/Library/Caches` | contents (folder kept; this app's own cache kept) |
   | Adobe media cache, index | `~/Library/Application Support/Adobe/Common/Media Cache Files`, `.../Media Cache` | contents |
   | Claude VM images | `~/Library/Application Support/Claude/vm_bundles` (and `Claude-3p`) | folder. Nothing else of Claude's is touched. |
   | npm, pnpm, Yarn | `~/.npm/_cacache`, `~/Library/pnpm/store`, `~/.yarn/berry/cache` | folder |
   | Gradle | `~/.gradle/caches`, `~/.gradle/wrapper/dists` | folder. Never all of `~/.gradle`: it can hold `gradle.properties` with signing settings. |
   | Maven | `~/.m2/repository` | folder |
   | Cargo | `~/.cargo/registry/cache`, `~/.cargo/registry/src` | folder |
   | Xcode DerivedData | `~/Library/Developer/Xcode/DerivedData` | folder |
   | Simulator caches | `~/Library/Developer/CoreSimulator/Caches` | folder |
   | Old logs | `~/Library/Logs` | only regular files not modified for 30+ days |

2. **Path guard** (`PathGuard.swift`), run again right before every single move or delete, not
   just at scan time. It refuses:
   - relative paths, and any path containing `..` or `.` parts;
   - anything outside the home folder, and the home folder itself (the home folder is resolved
     with `realpath` first);
   - symlinks anywhere along the path (each component is `lstat`ed), and any path whose resolved
     form differs from the one given. Symlinks found inside a cache are left alone, never followed;
   - anything that equals, sits inside, or **contains** a locked folder: iCloud Drive,
     `~/Library/CloudStorage`, `~/Library/Keychains`, `~/.ssh`, `~/.cache/node/corepack`, plus
     folders you add in Settings → Locked folders;
   - the same for the personal folders (Documents, Desktop, Pictures, Movies, Music, Downloads),
     with one exception: a large file or duplicate you tick may come from inside one. The folder
     itself, anything containing it, and everything the cache cleaner, app uninstaller and
     leftovers do stay refused there. Locked and your own folders win over personal ones.
   Comparisons are case-insensitive, like APFS.
3. **In-use check.** An item is skipped while its owning app runs. The app checks
   `NSWorkspace.runningApplications` plus the command lines of your own processes (like
   `pgrep -f`), re-checked live while the window is open and again right before cleaning.
   Adobe's Creative Cloud background services always run, so only Adobe editing apps (Premiere,
   Photoshop, After Effects, Illustrator, Media Encoder, Audition, InDesign, Lightroom,
   Character Animator) count.
4. **Trash first.** Items are moved to the Trash with `FileManager.trashItem`. History can put them
   back ("Put Back…") as long as they're still in the Trash; it never overwrites a folder an app
   has already rebuilt. Note: space is only freed once you empty the Trash, and the app says so.
   Permanent deletion is an opt-in setting that needs its own confirmation, and each permanent
   cleanup needs a second "I understand" checkbox.
5. **No admin rights.** No `sudo`, no authorization prompts, no privileged helper. Files macOS
   won't let a normal user remove are left in place and counted as "left in place".
6. **Deletion log.** Every run (items, every path moved or deleted, where it went in the Trash,
   skips and failures) is written to `~/Library/Application Support/MacClean/history.json` and
   shown in History.
7. **Full Disk Access** is optional. The app detects when it's missing (it tries to list folders
   macOS protects, such as `~/Library/Safari` and `~/.Trash`), explains what that means (some
   sizes are shown as "or more", the Trash size is hidden), and deep-links to System Settings.
8. **No telemetry, no network.** The app makes no network calls. The only external program it
   runs is `/usr/bin/tmutil listlocalsnapshots /` (read-only) to count local snapshots.
9. **Two deletion paths, never mixed.** The allowlist cleaner above is the only one that can
   pre-select anything or delete permanently. Things you pick one by one in later versions
   (apps, large files, duplicates) go through `TrashAction` instead: Trash only, re-checked with
   `PathGuard.checkTarget` right before moving, refused if the file changed since the scan
   (device, inode, size and date are compared), skipped while its app runs. Outside home it can
   only reach fixed roots such as `/Applications`; system folders (`/System`, `/Library`,
   `/usr`...) can never become one. The app uninstaller and leftovers use it; the file finders
   in later phases will too (see [docs/ROADMAP.md](docs/ROADMAP.md)).

"Review yourself" items are never deleted: big folders (Downloads, Trash, device backups, Xcode
archives and device support, Docker data), the five biggest `~/Library/Application Support`
folders, files over 1 GB outside `~/Library`, and `node_modules` folders untouched for 90+ days.
Each has only a "Reveal in Finder" button.

Sizes in the app use Finder's decimal units (1 GB = 1,000,000,000 bytes). `macclean-report` uses
the shell script's binary units so the two can be compared line by line.

## Why there is no App Sandbox

The Mac App Store requires the App Sandbox, and the sandbox only lets an app see its own
container. MacClean's whole job is to measure and clear *other* apps' caches (`~/Library/Caches`,
`~/.npm`, `~/.gradle`...), which the sandbox blocks. So MacClean can't be sandboxed and can't be
sold on the Mac App Store; it has to be distributed directly. It still runs with the Hardened
Runtime and no entitlements (`Resources/MacClean.entitlements` is empty).

## Distributing to other people

macOS Gatekeeper blocks downloaded apps unless they're signed with a **Developer ID** certificate
and **notarized** by Apple.

### With a paid Apple Developer account (99 USD/year), recommended

1. In Xcode (Settings → Accounts → Manage Certificates) or on developer.apple.com, create a
   **Developer ID Application** certificate and install it in your login keychain.
   `security find-identity -v -p codesigning` shows its exact name.
2. Store notary credentials once (use an app-specific password from appleid.apple.com):
   ```bash
   xcrun notarytool store-credentials macclean --apple-id you@example.com --team-id TEAMID
   ```
3. Make the release:
   ```bash
   VERSION=1.0.0 SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/release.sh
   ```
   It runs the tests, builds a universal app (Apple silicon and Intel) with the Hardened
   Runtime, notarizes and staples the app, puts it in a DMG next to an Applications link,
   signs, notarizes and staples the DMG, and writes `build/MacClean-<version>.dmg` and its
   SHA-256. It refuses to run with uncommitted changes, so a release always matches a commit.
4. Publish it yourself: tag the commit (`git tag v1.0.0 && git push --tags`), create a GitHub
   release for the tag, and attach the DMG and its `.sha256` file.

`scripts/notarize.sh <file>` notarizes a single `.app` or `.dmg` if you need it on its own.

### Release checklist

- [ ] `scripts/test.sh` passes.
- [ ] Try the release build on the oldest supported macOS (14) and on the current one: first
  launch and welcome, a cache scan and clean to the Trash, Put Back, Storage Map, Large Files,
  Login Items, the menu bar item, and Full Disk Access on and off.
- [ ] `scripts/release.sh` with your Developer ID finishes without errors.
- [ ] Open the downloaded DMG on another Mac (or another user account): no Gatekeeper warning.
- [ ] Tag, publish, and attach the DMG and checksum.

### Updates

MacClean has no auto-updater and makes no network connections, so it never checks for new
versions. People download new versions from GitHub Releases themselves.

`notarytool` and `stapler` ship with the Command Line Tools; Xcode isn't needed. The bundle
identifier (`com.flytorakib.macclean`) lives in `Resources/Info.plist` and `AppInfo` in
`Allowlist.swift`; change both if you fork and ship your own build.

### Without a paid account

- **Your own Mac:** `scripts/build-app.sh` signs ad-hoc. It runs fine on the Mac that built it.
- **A test DMG:** `VERSION=1.0.0 scripts/release.sh` runs every step except Apple's, ad-hoc
  signed.
- **Friends, technically comfortable:** send the DMG; they right-click → Open (macOS 14), or on
  macOS 15 open it once, then allow it in System Settings → Privacy & Security → "Open Anyway".
  This trains people to bypass Gatekeeper, so it isn't suitable for a wide audience.
- **Build from source:** others can clone the repo and run `scripts/build-app.sh` themselves.

Full Disk Access is tied to the app's code signature. With ad-hoc signing every rebuild is a
"new" app, so you'll need to turn Full Disk Access on again after rebuilding. A Developer ID
signature keeps it stable across updates.

## License

MIT. See [LICENSE](LICENSE).
