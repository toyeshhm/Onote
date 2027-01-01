#!/usr/bin/env bash
#
# Runs install.sh against a throwaway folder standing in for /Applications, with
# real ad-hoc signed bundles. The script under test is a copy with the folder
# rewritten, and this refuses to run it if any real path survives.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
apps="$tmp/Applications"
ours="com.toyeshhm.LectureNotes"

mkdir -p "$tmp/repo/scripts" "$apps"
sed "s|/Applications|$apps|g" "$root/scripts/install.sh" > "$tmp/repo/scripts/install.sh"
if grep -Eq "(^|[=\"' ])/Applications" "$tmp/repo/scripts/install.sh"; then
	echo "test-install: a real /Applications path survived the rewrite" >&2
	exit 1
fi

bundle() { # path, bundle id
	mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources/Scenery"
	cp /usr/bin/true "$1/Contents/MacOS/Onote"
	: > "$1/Contents/Resources/Scenery/scenery.json"
	cat > "$1/Contents/Info.plist" <<-PLIST
		<?xml version="1.0" encoding="UTF-8"?>
		<plist version="1.0"><dict>
		<key>CFBundleExecutable</key><string>Onote</string>
		<key>CFBundleIdentifier</key><string>$2</string>
		<key>CFBundleShortVersionString</key><string>9.9</string>
		</dict></plist>
	PLIST
	codesign --force --options runtime \
		--entitlements "$root/App/Resources/Onote.entitlements" --sign - "$1" 2>/dev/null
}

install() { bash "$tmp/repo/scripts/install.sh" > "$tmp/out" 2>&1; }
fail() { echo "test-install: $1" >&2; cat "$tmp/out" >&2; exit 1; }

bundle "$tmp/repo/.build-xcode/Build/Products/Release/Onote.app" "$ours"

# Old copies of this app go, because two copies would watch the same inbox.
bundle "$apps/Lecture Notes.app" "$ours"
bundle "$apps/LectureNotes.app" "$ours"
install || fail "install failed"
[ -d "$apps/Onote.app" ] || fail "Onote.app was not installed"
[ ! -e "$apps/Lecture Notes.app" ] || fail "Lecture Notes.app was left behind"
[ ! -e "$apps/LectureNotes.app" ] || fail "LectureNotes.app was left behind"

# Somebody else's app under an old name stays.
bundle "$apps/LectureNotes.app" "com.example.other"
install || fail "reinstall failed"
[ -d "$apps/LectureNotes.app" ] || fail "removed an app that is not ours"

# And one under the new name is never replaced.
rm -rf "$apps/Onote.app"
bundle "$apps/Onote.app" "com.example.other"
if install; then fail "replaced an app that is not ours"; fi
grep -q "com.example.other" "$apps/Onote.app/Contents/Info.plist" || fail "foreign Onote.app was changed"

echo "test-install: ok"
