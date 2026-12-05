#!/bin/sh
# Writes the API reports of api/, one per library, from swift-api-digester. Each comes from one system only, where the
# CI checks it: Foundation names its types differently on Linux and on Apple systems.
# - HeardfixCore: Linux, in the image of the ios job of .gitlab-ci.yml, through Docker on a Mac.
# - Heardfix and HeardfixUI: the iOS simulator, with the Xcode of the ios-api workflow of codemagic.yaml.
# Usage, from ios/: scripts/api-report.sh [core|apple], both by default.
set -eu

SWIFT_IMAGE=swift:6.3
cd "$(dirname "$0")/.."
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

# Renders the dump of a module into api/<module>.api.
render() {
    swift scripts/APIReport.swift "$work_dir/$1.json" > "api/$1.api"
}

core_report() {
    if [ "$(uname)" != Linux ]; then
        docker run --rm --volume "$PWD:/ios" --workdir /ios "$SWIFT_IMAGE" scripts/api-report.sh core
        return
    fi
    swift build --target HeardfixCore --scratch-path "$work_dir/build"
    swift-api-digester -dump-sdk -module HeardfixCore -I "$work_dir/build/debug/Modules" -o "$work_dir/HeardfixCore.json"
    render HeardfixCore
}

apple_reports() {
    products="$work_dir/derived/Build/Products/Debug-iphonesimulator"
    xcodebuild build -quiet -scheme HeardfixUI -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work_dir/derived"
    for module in Heardfix HeardfixUI; do
        xcrun swift-api-digester -dump-sdk -module "$module" -I "$products" \
            -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios13.0-simulator -o "$work_dir/$module.json"
        render "$module"
    done
}

mkdir -p api
case "${1:-all}" in
    core) core_report ;;
    apple) apple_reports ;;
    # Two commands rather than &&, which would turn off set -e inside core_report.
    all)
        core_report
        apple_reports
        ;;
    *) echo "Usage: scripts/api-report.sh [core|apple]" >&2 && exit 1 ;;
esac
