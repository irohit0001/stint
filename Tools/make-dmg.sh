#!/bin/zsh
# Makes the disk image for a release: build/Stint-<version>.dmg
#
#   Tools/make-dmg.sh                  builds the last commit from a clean copy, without your signing team, and packs it
#   Tools/make-dmg.sh path/Stint.app   packs an app that is already built
#
# Uses only what comes with macOS and Xcode.
set -euo pipefail

project=${0:A:h:h}
work=$(mktemp -d)
volume=/Volumes/Stint
device=""
fail() { print -u2 "make-dmg: $1"; exit 1 }
tidy() { [[ -z $device ]] || hdiutil detach -quiet $device || true; rm -rf $work }
trap tidy EXIT

[[ ! -e $volume ]] || fail "a disk named Stint is already open. Eject it first."

swiftc -swift-version 5 -O -o $work/DiskImage $project/Tools/DiskImage.swift &
drawing=$!
if (( $# )); then
    app=${1:A}
else
    # A clean copy holds nothing private: Config/Signing.xcconfig isn't in git.
    git clone -q --no-hardlinks $project $work/source
    print "Building $(git -C $project log -1 --format='%h %s')"
    xcodebuild -project $work/source/Stint.xcodeproj -scheme Stint -configuration Release -derivedDataPath $work/build build > $work/log.txt 2>&1 || { grep error: $work/log.txt >&2 || tail -20 $work/log.txt >&2; fail "the build failed" }
    app=$work/build/Build/Products/Release/Stint.app
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u $app 2>/dev/null || true
fi
wait $drawing

# A signature with a team carries the name and email of whoever built it.
codesign --verify --deep --strict $app
for part in $app $app/Contents/PlugIns/*.appex(N); do
    [[ $(codesign -dv $part 2>&1) == *Signature=adhoc* ]] || fail "${part:t} is signed by a team. Release the one built without it."
done
private=($HOME "$(git -C $project config user.name || true)" "$(git -C $project config user.email || true)")
clean() { for text in $private; do [[ -z $text ]] || ! grep -rqaF -- $text $1 || fail "$1 contains \"$text\""; done }
clean $app

version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' $app/Contents/Info.plist)
result=$project/build/Stint-$version.dmg

# What's on the disk
hdiutil create -quiet -size $(( $(du -sm $app | cut -f1) + 12 ))m -fs HFS+ -volname Stint $work/draft.dmg
attached=$(diskutil image attach --nobrowse $work/draft.dmg)
device=${attached%%[[:space:]]*}
[[ -d $volume ]] || fail "the disk didn't open at $volume"
ditto --norsrc --noextattr $app $volume/Stint.app
ln -s /Applications $volume/Applications
mkdir $volume/.background
$work/DiskImage background $volume/.background/background.tiff
cp $app/Contents/Resources/AppIcon.icns $volume/.VolumeIcon.icns
$work/DiskImage window $volume
private+=($work ${work:A})
clean $volume/.DS_Store
rm -rf $volume/.fseventsd $volume/.Trashes
hdiutil detach -quiet $device
device=""

# Small and read-only
mkdir -p $project/build
rm -f $result
hdiutil convert -quiet $work/draft.dmg -format ULMO -o $result
hdiutil verify -quiet $result
print "$result  $(du -k $result | cut -f1) KB"
shasum -a 256 $result | cut -d' ' -f1
