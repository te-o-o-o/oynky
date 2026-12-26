#!/bin/sh
# Publishes the release named by VERSION in bundle.sh, from this Mac: GitHub's macOS runners are too often unavailable.
# `./release.sh --dry-run` makes the same files in .build/release-files and stops before the tag.
set -eu
cd "$(dirname "$0")"

MACSEAL=${MACSEAL:-../macseal-builder/macseal-builder}
TAG=v$(sed -n 's/^VERSION=\([0-9.]*\).*/\1/p' bundle.sh)
APP=.build/oynky.app
OUT=.build/release-files
fail() { echo "release: $1" >&2; exit 1; }

# The CHANGELOG section of this version, without its title.
notes=$(awk -v v="${TAG#v}" '$0 ~ "^## " v " " {on=1; next} /^## / {on=0} on' CHANGELOG.md)
[ -n "$notes" ] || fail "no dated section for ${TAG#v} in CHANGELOG.md"
if [ "${1-}" != --dry-run ]; then
    git fetch -q origin main --tags
    [ -z "$(git status --porcelain)" ] || fail "commit your changes first"
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "HEAD is not origin/main"
    [ -z "$(git tag -l "$TAG")" ] || fail "$TAG already exists"
fi

swift test
./bundle.sh
# The one release identity, so macOS sees every version as the same app. doctor stops here on a bad app.
"$MACSEAL" sign "$APP"
"$MACSEAL" doctor "$APP"

rm -rf "$OUT"
mkdir -p "$OUT/dmg"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$OUT/oynky-macos-universal.zip"
# The app next to an Applications link: open it and drag one onto the other.
ditto "$APP" "$OUT/dmg/oynky.app"
ln -s /Applications "$OUT/dmg/Applications"
# HFS+ with lzma: less than half the default APFS + zlib image (measured on wrkspaces), opens on macOS 10.15+.
hdiutil create -quiet -volname oynky -srcfolder "$OUT/dmg" -ov -fs HFS+ -format ULMO "$OUT/oynky-macos-universal.dmg"
{
    printf '%s\n' "$notes"
    cat <<'NOTES'

### Install

Download `oynky-macos-universal.dmg`, open it and drag `oynky.app` onto Applications. The `.zip` holds the same app.
The binary inside is also the command line tool: `/Applications/oynky.app/Contents/MacOS/oynky top`.

The app is not signed with an Apple Developer ID, so macOS blocks it on first launch and only offers **Done** or **Move to Trash**: pick **Done**, then **Open Anyway** in System Settings → Privacy & Security. Or run once:

```sh
xattr -d com.apple.quarantine /Applications/oynky.app
```
NOTES
} > "$OUT/notes.md"

[ "${1-}" != --dry-run ] || { echo "dry run: files in $OUT, nothing published"; exit 0; }
git tag "$TAG"
git push -q origin "$TAG"
gh release create "$TAG" "$OUT"/oynky-macos-universal.dmg "$OUT"/oynky-macos-universal.zip --verify-tag --title "$TAG" --notes-file "$OUT/notes.md"
