#!/bin/bash
# Builds a fictional home folder for Product Hunt screenshots. Nothing in it is real:
# every name, project and file is made up, and the bulk is APFS clones of one random
# blob, so "24 GB of caches" costs about 64 MB of real disk.
#
#   docs/marketing/phlisting/media/seed-demo-home.sh [dir]   (default: /Users/Shared/Home)
# The path must contain no symlinks (not /tmp), or the app shows full paths instead of ~.
#
# Re-running wipes and rebuilds the folder, so every capture starts from the same state.
set -euo pipefail
H="${1:-/Users/Shared/Home}"
case "$H" in /|"$HOME"|"$HOME"/) echo "refusing to seed $H" >&2; exit 1;; esac
rm -rf "$H"; mkdir -p "$H"
BLOB="$H/.seed-blob"
dd if=/dev/urandom of="$BLOB" bs=1m count=64 status=none

# clone <dest-file> <count of 64 MB clones, written as dest.1 dest.2 ...>
clone() { mkdir -p "$(dirname "$1")"; for i in $(seq 1 "$2"); do cp -c "$BLOB" "$1.$i"; done; }
# real <dest-file> <MB>: a real (non-clone) file, for duplicates
real() { mkdir -p "$(dirname "$1")"; dd if=/dev/urandom of="$1" bs=1m count="$2" status=none; }

# --- Safe caches (the allowlist) ---
clone "$H/Library/Caches/com.northwind.editor/media/thumb"      28
clone "$H/Library/Caches/com.lumen.notes/blobs/b"               12
clone "$H/Library/Caches/com.harbor.browser/Cache/data"         34
clone "$H/Library/Caches/com.example.photostudio/previews/p"    22
clone "$H/.npm/_cacache/content-v2/sha512/x"                    33
clone "$H/.gradle/caches/modules-2/files-2.1/jar"               41
clone "$H/.gradle/wrapper/dists/gradle-8.10-bin/dist"           3
clone "$H/.cargo/registry/cache/index/crate"                    9
clone "$H/Library/Developer/Xcode/DerivedData/TravelPlanner-abcdefghijk/Build/obj" 96
clone "$H/Library/Developer/Xcode/DerivedData/RecipeBox-lmnopqrstuv/Build/obj"     47
clone "$H/Library/Developer/CoreSimulator/Caches/dyld/cache"    17
mkdir -p "$H/Library/Logs/DemoApp"
for i in $(seq 1 6); do cp -c "$BLOB" "$H/Library/Logs/DemoApp/session-$i.log"; done
touch -t 202609010900 "$H/Library/Logs/DemoApp/"*.log      # older than 30 days

# --- Review-only items ---
clone "$H/Library/Application Support/Northwind Editor/Projects/p" 30
clone "$H/Library/Application Support/Lumen Notes/Store/s"          14
mkdir -p "$H/Downloads" "$H/Documents" "$H/Movies" "$H/Desktop"
cp -c "$BLOB" "$H/Downloads/tmp" && for i in $(seq 1 24); do cat "$BLOB"; done > "$H/Movies/Team-offsite-recording.mov"
for i in $(seq 1 12); do cat "$BLOB"; done > "$H/Downloads/Design-assets-archive.zip"
for i in $(seq 1 5);  do cat "$BLOB"; done > "$H/Downloads/Demo-installer-3.2.dmg"
rm "$H/Downloads/tmp"
real "$H/Downloads/Brand-photos.zip" 180
cp "$H/Downloads/Brand-photos.zip" "$H/Documents/Brand-photos.zip"
real "$H/Desktop/Quarterly-slides.key" 96
cp "$H/Desktop/Quarterly-slides.key" "$H/Documents/Quarterly-slides copy.key"
real "$H/Downloads/Podcast-episode-12.mp3" 72
cp "$H/Downloads/Podcast-episode-12.mp3" "$H/Movies/Podcast-episode-12.mp3"
touch -t 202605011200 "$H/Downloads/Design-assets-archive.zip" "$H/Downloads/Demo-installer-3.2.dmg"

rm "$BLOB"
echo "$H"
