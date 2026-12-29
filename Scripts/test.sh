#!/bin/zsh -f
emulate -R zsh
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd -P -- "${0:A:h:h}"

die() { print -u2 -r -- "$1"; exit 1; }
(( $# == 0 )) || die 'Usage: /bin/zsh Scripts/test.sh'

for directory in Scripts Sources Sources/{Core,Shared,Widget} Tests \
                 Tests/{CLI,CLI/Fixtures,Core,Dates,Network,Public,Widget}; do
    [[ -d "$directory" && ! -L "$directory" ]] || die "Expected a project directory: $directory"
done
coreSources=(Sources/{Shared,Core}/*.swift)
widgetSources=(Sources/{Widget,Shared}/*.swift)
fixtures=(Tests/CLI/Fixtures/protocol-{ok,error,hang})
for input in "${coreSources[@]}" "${widgetSources[@]}" "${fixtures[@]}" \
             Tests/{CLI,Core,Dates,Network}/main.swift Tests/Public/{ForecastTests.swift,fixture.json} \
             Tests/Widget/WidgetTests.swift; do
    [[ -f "$input" && ! -L "$input" ]] || die "Expected a regular project file: $input"
done

if [[ ! -e .build && ! -L .build ]]; then mkdir .build; fi
[[ -d .build && -O .build && ! -L .build ]] || die 'Expected a local .build directory owned by this user.'
permissions=$(stat -f '%Lp' .build)
(( (8#$permissions & 8#022) == 0 )) || die 'The .build directory must not be writable by other users.'

stage=$(mktemp -d .build/.tests.XXXXXXXX)
readonly stage
cleanup() {
    if [[ "$stage" == .build/.tests.???????? && ! -L .build && -d "$stage" && ! -L "$stage" ]]; then
        /bin/rm -rf -- "$stage"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

mkdir -p "$stage/cache" "$stage/.build" "$stage/Tests/CLI/Fixtures"
compiler=(xcrun --sdk macosx swiftc -target arm64-apple-macosx14.0 -module-cache-path "$PWD/$stage/cache")
swift6=("${compiler[@]}" -swift-version 6)

"${swift6[@]}" "${coreSources[@]}" Tests/Core/main.swift -o "$stage/core"
for zone in Asia/Shanghai America/Los_Angeles UTC; do
    for language in en zh-Hans; do
        print -r -- "Core ($zone, $language)"
        TZ="$zone" "$stage/core" -AppleLanguages "($language)"
    done
done

print 'Date parsing'
"${swift6[@]}" Sources/Core/ExplicitTimes.swift Tests/Dates/main.swift -o "$stage/dates"
"$stage/dates"

print 'Public forecast fixture'
"${swift6[@]}" -parse-as-library Sources/Widget/Forecast.swift Tests/Public/ForecastTests.swift -o "$stage/public"
"$stage/public" Tests/Public/fixture.json

# Exercise the protocol with local mock processes, including the timeout path.
print 'CLI protocol fixtures'
cp "${fixtures[@]}" "$stage/Tests/CLI/Fixtures/"
chmod 700 "$stage/Tests/CLI/Fixtures/"protocol-{ok,error,hang}
"${swift6[@]}" -DCLI_TESTS Sources/Shared/WatchLanguage.swift Sources/Core/UsageReader.swift Tests/CLI/main.swift -o "$stage/cli"
(cd "$stage" && ./cli)

print 'Network policy and simulated byte streams'
"${swift6[@]}" -parse-as-library Sources/Shared/PublicAPI.swift Tests/Network/main.swift -o "$stage/network"
"$stage/network"

print 'Widget (Asia/Shanghai)'
"${compiler[@]}" -swift-version 5 -DPREVIEW -parse-as-library \
    "${widgetSources[@]}" Tests/Widget/WidgetTests.swift -o "$stage/widget"
(cd "$stage" && TZ=Asia/Shanghai ./widget)

# Publish only fresh renders. Never follow a link at a preview destination.
previews=(.build/preview{0..7}.png .build/preview-en{0..7}.png)
for file in "${previews[@]}"; do
    [[ -s "$stage/$file" && -f "$stage/$file" && ! -L "$stage/$file" ]] || die "Missing render: $file"
    [[ ! -L "$file" && ( ! -e "$file" || ( -f "$file" && -O "$file" ) ) ]] || die "Unsafe destination: $file"
done
for file in "${previews[@]}"; do mv -fh "$stage/$file" "$file"; done
print 'All offline tests passed. Widget previews are in .build/.'
