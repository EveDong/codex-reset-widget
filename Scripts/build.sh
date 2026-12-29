#!/bin/zsh -f
emulate -R zsh
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd -P -- "${0:A:h:h}"

die() { print -u2 -r -- "$1"; exit 1; }
(( $# == 0 )) || die 'Usage: /bin/zsh Scripts/build.sh'

for directory in Scripts Sources Sources/{App,Core,Shared,Widget} Resources; do
    [[ -d "$directory" && ! -L "$directory" ]] || die "Expected a project directory: $directory"
done
appSources=(Sources/{App,Core,Shared}/*.swift)
widgetSources=(Sources/{Widget,Shared}/*.swift)
for input in "${appSources[@]}" "${widgetSources[@]}" Scripts/BuildTools.swift \
             Resources/{App-Info.plist,Widget-Info.plist,Widget.entitlements,AppIcon.png}; do
    [[ -f "$input" && ! -L "$input" ]] || die "Expected a regular project file: $input"
done
plutil -lint Resources/{App-Info.plist,Widget-Info.plist,Widget.entitlements}

if [[ ! -e .build && ! -L .build ]]; then mkdir .build; fi
[[ -d .build && -O .build && ! -L .build ]] || die 'Expected a local .build directory owned by this user.'
permissions=$(stat -f '%Lp' .build)
(( (8#$permissions & 8#022) == 0 )) || die 'The .build directory must not be writable by other users.'

# Only the private staging directory is removed on exit. After a successful
# atomic exchange it also contains the previous, verified Reset Watch bundle.
stage=$(mktemp -d .build/.reset-watch.XXXXXXXX)
readonly stage
cleanup() {
    if [[ "$stage" == .build/.reset-watch.???????? && ! -L .build && -d "$stage" && ! -L "$stage" ]]; then
        /bin/rm -rf -- "$stage"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

app="$stage/Reset Watch.app"
widget="$app/Contents/PlugIns/ResetWatchWidget.appex"
output='.build/Reset Watch.app'
mkdir -p "$stage/cache" "$app/Contents/"{MacOS,Resources} "$widget/Contents/MacOS"
cp Resources/App-Info.plist "$app/Contents/Info.plist"
cp Resources/Widget-Info.plist "$widget/Contents/Info.plist"

compiler=(xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx14.0
          -module-cache-path "$PWD/$stage/cache")
"${compiler[@]}" Scripts/BuildTools.swift -o "$stage/build-tools"
"$stage/build-tools" icon

"${compiler[@]}" -O -parse-as-library -application-extension \
    -module-name ResetWatchWidget -framework SwiftUI -framework WidgetKit \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "${widgetSources[@]}" -o "$widget/Contents/MacOS/ResetWatchWidget"
codesign --force --sign - --timestamp=none --entitlements Resources/Widget.entitlements "$widget"
codesign --verify --strict --verbose=2 "$widget"

"${compiler[@]}" -O -module-name ResetWatch "${appSources[@]}" -o "$app/Contents/MacOS/ResetWatch"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# Refuse to replace any unrelated, modified, or symlinked destination.
previous=new
if [[ -e "$output" || -L "$output" ]]; then
    [[ -d "$output" && -O "$output" && ! -L "$output" ]] || die "Unsafe destination: $output"
    previous=$(stat -f '%i' "$output")
    info="$output/Contents/Info.plist"
    [[ ! -L "$output/Contents" && -f "$info" && ! -L "$info" ]] || die "Invalid bundle: $output"
    identifier=$(plutil -extract CFBundleIdentifier raw -o - Resources/App-Info.plist)
    [[ "$(plutil -extract CFBundleIdentifier raw -o - "$info")" == "$identifier" &&
       "$(plutil -extract CFBundleExecutable raw -o - "$info")" == ResetWatch ]] || die "Unrelated bundle: $output"
    codesign --verify --deep --strict --verbose=2 "$output"
fi
"$stage/build-tools" publish "$previous"
print -r -- "Built $output"
